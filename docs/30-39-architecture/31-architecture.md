# 31 Architecture

```text
IPTV client / external playlist manager
   │  stream: http://<HOST>:6878/ace/getstream?id=<hash>
   ▼
[gluetun] ──netns──► [acestream: outpace]
                         │  outpace P2P through the VPN
                         │  inbound only when port forwarding is enabled
                         ▼
                    VPN provider
```

## Containers

| Service | Image | Responsibility |
|---|---|---|
| gluetun | `qmcgaw/gluetun` (official, digest-pinned) | VPN tunnel to the configured provider, firewall/kill switch, optional port forwarding, control server bound to loopback (`127.0.0.1:8001`), publishes `6878` |
| acestream | `ghcr.io/biquinisdonrodrigo/miniace-outpace:latest` | outpace engine + Gluetun/VPN port supervisor |

There are no other services: Kubo, IPFS/IPNS sync, the playlist HTTP server
and Python were removed. Playlist management is delegated to an external
project that calls the engine API.

## Key design decisions

- **The engine shares Gluetun's network namespace**
  (`network_mode: service:gluetun`), so it egresses through the VPN and can
  bind the forwarded port directly. Gluetun publishes the HTTP port and owns
  the firewall.
- **VPN configuration is separate.** Provider settings and credentials are in
  `gluetun.env` (loaded only by the Gluetun container). A small wrapper
  entrypoint publishes the port-forwarding mode (`on`, `off` or `static`) and,
  in `static` mode, the fixed port to the shared state volume; the engine
  container mounts that volume read-only.
- **Three P2P modes, one supervisor.**
  - `on` (native port forwarding): the engine binds only the port announced by
    Gluetun and restarts when it rotates.
  - `static` (provider-assigned fixed port, for example AirVPN): the wrapper
    allows the port on the tunnel firewall and publishes it; the engine binds
    it after the VPN reports running and follows changes to the static port
    file.
  - `off` (no port forwarding): the engine runs outbound-only with inbound
    serving disabled and never waits for a port. See
    [32 P2P port forwarding](32-p2p-port-forwarding.md).
- **Only the engine is tunneled.** There is no other Docker-network service;
  all engine traffic follows the VPN.
- **Only the acestream image is custom.** Gluetun runs the official image,
  with a read-only mounted wrapper script that only writes the mode flag
  before executing `/gluetun-entrypoint`.
- **The image is multi-arch.** The same tag is published for `linux/amd64`,
  `linux/arm64` and `linux/arm/v7`; the engine binary comes from the official
  outpace image and is identical across architectures.

## Startup order

Compose starts Gluetun first (`depends_on`), but `depends_on` only waits for
the container to exist, not for the VPN to be ready. The stack is designed for
that:

- Gluetun's wrapper writes the port-forwarding mode (and static port when
  applicable) before starting Gluetun.
- The engine supervisor waits for the Gluetun control API to answer before it
  trusts the mode flag or reports VPN status.
- In mode `on` it waits for a valid announced port; in `static` mode it waits
  until Gluetun reports the VPN running and reads the static port; in `off`
  mode it waits until Gluetun reports the VPN running.

## Inside the acestream container

`entrypoint.sh` starts two background loops and stays in the foreground:

| Process | Role |
|---|---|
| `outpace.sh` → `start_engine` | Supervises outpace: waits for Gluetun, resolves the mode/port, spawns `outpace serve`, restarts on crash, port rotation/change or required port recovery |
| `outpace.sh` → `port_watch_loop` | In `on` and `static` modes, polls every `PORT_WATCH_INTERVAL_S` and stops the engine when the port rotates/changes or disappears |

The supervisor probes outpace through its own `outpace healthcheck`
command against `OUTPACE_BIND`. It does not depend on the outpace PID, so a
crashed daemon is detected even if a shell wrapper is still present.
