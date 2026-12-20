# 52 The engine image

`images/outpace/` is the only custom image in the stack. It bundles the
outpace engine and the Gluetun/VPN supervisor in a single container and is
built for `linux/amd64`, `linux/arm64` and `linux/arm/v7`.

## Dockerfile

- Stage `outpace`: `ghcr.io/outpace-stream/outpace-engine` pinned by the 1.5.1
  multi-arch index digest. It provides the static `outpace` binary and its
  AGPL-3.0 licence.
- Final base: `debian:bookworm-slim` pinned by digest. No Python runtime.
- Installs only `bash`, `ca-certificates`, `curl`, `iproute2`, `bmon` and
  `net-tools`; no Python packages and no engine tarball are downloaded.
  `iproute2` provides `ss`, `net-tools` provides `netstat`/`ifconfig` and
  `bmon` provides bandwidth monitoring for diagnostics.
- Copies `outpace` to `/opt/miniace-outpace/outpace`, the licence to
  `/usr/share/doc/outpace/LICENSE` and the image notice to
  `/usr/share/doc/outpace/NOTICE`.
- Copies `entrypoint.sh`, `outpace.sh` and `healthcheck.sh` to
  `/opt/miniace-outpace/`.
- Defaults in the image: `OUTPACE_BIND=0.0.0.0:6878`,
  `OUTPACE_DATA_DIR=/acestream/outpace`, Gluetun control/state paths
  (`GLUETUN_CONTROL_BASE`, `GLUETUN_PORT_FILE`, `GLUETUN_PORT_FORWARDING_FILE`,
  `GLUETUN_STATIC_PORT_FILE`) and `PORT_WATCH_INTERVAL_S=10`. Every `OUTPACE_*`
  setting can be overridden from `.env`.
- Healthcheck: runs `/opt/miniace-outpace/healthcheck.sh`, which asks outpace's
  own `healthcheck` command about the configured `OUTPACE_BIND` endpoint.
- Entrypoint: `/opt/miniace-outpace/entrypoint.sh`.

The outpace binary is static (musl), so the same artifact runs on the glibc
base image. The image is tagged
`ghcr.io/biquinisdonrodrigo/miniace-outpace:latest`.

Pin only an upstream **release** tag (`X.Y.Z`). Its index contains
`linux/amd64`, `linux/arm64` and `linux/arm/v7`. The upstream `edge` and
`sha-<commit>` tags are built for `linux/amd64` only; using one makes the
ARM stages fail with `no match for platform in manifest`.

## entrypoint.sh

Sources `outpace.sh`, validates integration configuration, clears per-run
state markers, then starts:

- `start_engine &` — the outpace supervisor;
- `port_watch_loop &` — the port rotation/change watcher (active with port
  forwarding `on` or `static`);
- `wait` — stays in the foreground. A `TERM`/`INT` trap stops both loops and
  outpace cleanly.

Unlike earlier versions, there is no Python foreground process and no
playlist server. The container exits only on shutdown, not when a queued
playlist script exits.

## outpace.sh

Pure function and variable definitions (no side effects when sourced):

| Function | Role |
|---|---|
| `validate_outpace_config` | Rejects malformed integration values and missing binary |
| `outpace_alive` | Runs outpace's own `healthcheck` against `OUTPACE_BIND` |
| `query_gluetun_vpn_status` | Reads `/v1/vpn/status`, marks control API seen |
| `query_gluetun_port` | Resolves the announced port for mode `on` (control API → status file fallback) |
| `query_static_port` | Reads and validates `/tmp/gluetun/static_port` for mode `static` |
| `current_forwarded_port` | Returns the current port for `on`/`static` |
| `read_port_forwarding_mode` | Reads `on`/`off`/`static` published by the Gluetun wrapper |
| `is_valid_port` | Validates a TCP port number |
| `outpace_pids` / `stop_engine` / `sweep_engine_leftovers` | Process management via `/proc` (the image ships no `ps`) |
| `start_outpace` | Spawns `outpace serve` with integration overrides and the `.env` environment |
| `start_engine` | Supervisor loop: wait for Gluetun, resolve mode/port, spawn, readiness probe, backoff |
| `port_watch_loop` | In port-forwarding mode, detects rotations and stops the engine |
| `engine_init` | Validates configuration, creates data/cache dirs, clears per-run state |

The supervisor forces `OUTPACE_ENABLE_PORT_MAPPING=0` (Gluetun owns
NAT-PMP/UPnP), sets `OUTPACE_PEER_LISTEN=0.0.0.0:<port>` when port forwarding
is `on` or `static`, and forces `OUTPACE_ENABLE_INBOUND=0` when it is `off`.
It no longer forces `OUTPACE_ACE_COMPAT=1`; the default comes from
`.env.example`/Compose but can be disabled. Behavior details in
[32 P2P port forwarding](../30-39-architecture/32-p2p-port-forwarding.md).

## Gluetun wrapper

`gluetun/entrypoint.sh` is mounted read-only into the Gluetun container and
used as its entrypoint. It interprets `VPN_PORT_FORWARDING` (`on`, `off` or
`static`), atomically writes the mode to `/tmp/gluetun/port_forwarding` and,
in `static` mode, the validated `VPN_PORT_FORWARDING_STATIC_PORT` to
`/tmp/gluetun/static_port`. In `static` mode it starts Gluetun with
`VPN_PORT_FORWARDING=off` and appends the port to
`FIREWALL_VPN_INPUT_PORTS`; it never copies any VPN credential to the engine
container.

## Build and test locally

```sh
docker compose build acestream                  # build with the compose context
docker compose up -d --build                    # rebuild and run the whole stack
docker build -t miniace-outpace-test images/outpace     # image only
```

To build the multi-arch manifest locally (requires Buildx and QEMU for the
ARM targets):

```sh
docker buildx build \
  --platform linux/amd64,linux/arm64,linux/arm/v7 \
  -t miniace-outpace-test images/outpace
```

See [53 CI/CD](53-ci-cd.md) for the published platforms.

## Validation checklist

Before publishing a new outpace digest or engine change:

1. Build all three platforms:
   `docker buildx build --platform linux/amd64,linux/arm64,linux/arm/v7 images/outpace`.
2. amd64: start the stack with a real VPN or a mock Gluetun control API and
   confirm `/healthz` on the configured API port.
3. With `VPN_PORT_FORWARDING=on`, confirm the engine binds the announced port
   and no static port; rotate `data/gluetun/forwarded_port` or the control API
   response and confirm the supervisor respawns outpace on the new port.
4. With `VPN_PORT_FORWARDING=static`, confirm the wrapper publishes the fixed
   port and firewall allowance, Gluetun starts in no-port mode, and the engine
   binds the static port without querying `/v1/portforward`.
5. With `VPN_PORT_FORWARDING=off`, confirm the engine starts after the VPN
   reports running, logs inbound disabled, and exposes no P2P inbound listener.
6. Confirm a stale port file cannot start the engine before the control API is
   reached in the current container run.
7. arm64: repeat on real hardware when available (QEMU is only a compatibility
   smoke test, not a performance test).
8. armv7: start the image under QEMU and check `/healthz`; do not draw
   throughput conclusions from emulation.
9. Check `docker stats` and the `/streams` counters with several concurrent
   streams, especially on ARM.

## Licence

outpace is **AGPL-3.0-or-later**. The image redistributes its unmodified
binary; the licence and source reference are included in the image and in
[NOTICE](../../NOTICE). miniace-Outpace's own scripts remain
AGPL-3.0-or-later.
