# 32 P2P port forwarding

AceStream is a P2P protocol: accepting inbound connections improves peer
participation. Not every VPN provider offers a forwarded inbound port. Gluetun
abstracts this through `VPN_PORT_FORWARDING` in `gluetun.env`.

miniace-Outpace supports both outcomes without changing any script:

- `VPN_PORT_FORWARDING=on` — the engine binds only the port announced by
  Gluetun; there is no fallback to a static port (e.g. 8621) and no port
  mapping by outpace itself.
- `VPN_PORT_FORWARDING=off` — the engine runs outbound-only, with inbound
  serving disabled (`OUTPACE_ENABLE_INBOUND=0`) and no port wait.

A temporary loss of the forwarded port stops the engine and waits for a valid
port; it never switches automatically to no-port mode. Changing the mode
requires recreating `gluetun` and `acestream` (`docker compose up -d`) so the
mode file and engine restart together.

## How the mode is resolved

`gluetun/entrypoint.sh` runs before the official `/gluetun-entrypoint` and
writes the normalized value of `VPN_PORT_FORWARDING` to
`/tmp/gluetun/port_forwarding` in the shared volume. The engine reads it only
after the Gluetun control API answers, so a file left from a previous run
cannot be trusted before Gluetun has started in this run.

## How the port is resolved

`query_gluetun_port()` in `images/outpace/outpace.sh` tries, in order:

1. Gluetun control API `GET /v1/portforward` (loopback `:8001` inside the
   shared network namespace). When the control server answers, its answer is
   authoritative: a missing port (`"port":0`) counts as "not available" and
   the status file is ignored, so a stale file cannot resurrect a port Gluetun
   no longer holds.
2. Only after the control API has answered at least once in this container
   run, and only while the API is unreachable (for example while Gluetun
   restarts), the status file `/tmp/gluetun/forwarded_port` (from the shared
   volume `data/gluetun/`) is consulted.

`/v1/vpn/status` is used to know when the tunnel reports `running`; no-port
mode waits for this before starting outpace. `query_gluetun_port` values are
cached in `$STATE_DIR/gluetun_p2p_port` (`/tmp/miniace-outpace/`), and the port
the engine is currently bound to is kept in `$STATE_DIR/active_p2p_port`.
These state files and the API-seen marker are cleared on every container
start.

## Supervision

`start_engine` spawns `outpace serve` with the container environment from
`.env`, overriding only integration values:

- `VPN_PORT_FORWARDING=on`:
  - `OUTPACE_PEER_LISTEN=0.0.0.0:<forwarded>`;
  - `OUTPACE_ENABLE_INBOUND` remains as configured in `.env` (default 1);
  - `OUTPACE_ENABLE_PORT_MAPPING=0`.
- `VPN_PORT_FORWARDING=off`:
  - `OUTPACE_ENABLE_INBOUND=0` (forced);
  - `OUTPACE_ENABLE_PORT_MAPPING=0`;
  - no `OUTPACE_PEER_LISTEN` override; no inbound listener is exposed.

`OUTPACE_BIND`, `OUTPACE_DATA_DIR` and all other `OUTPACE_*` settings come
from `.env`, with Compose defaults where needed. Readiness is outpace's own
healthcheck against `OUTPACE_BIND`, polled for up to 60 seconds.

- Orphan processes from previous runs are swept before each start (they keep
  holding the P2P port and wedge fresh starts).
- Crashes back off exponentially (3 → 60 s); restarts caused by a port
  rotation respawn immediately.
- There is no settings API or post-start settings sync: outpace reads its
  configuration from the environment once, at process start.

## Rotation watcher

When port forwarding is enabled, providers may rotate the port on reconnect.
`port_watch_loop` polls every `PORT_WATCH_INTERVAL_S` (default 10 s); when the
announced port differs from `active_p2p_port`, it stops the engine and the
supervisor respawns it bound to the new port. When Gluetun stops announcing a
port entirely, the watcher also stops the engine; the supervisor then waits
until a port is announced again, so the engine never keeps binding a port the
VPN no longer forwards. In-flight streams are interrupted for a few seconds.
When `VPN_PORT_FORWARDING=off`, the watcher does nothing.

## NAT-PMP renewal hiccups

Gluetun refreshes the NAT-PMP mapping every 45 s for a 60 s lease for
providers that use NAT-PMP. Some gateways occasionally refuse a renewal
datagram; the pinned Gluetun build retries refused datagrams like timeouts
([gluetun #3464](https://github.com/passteque/gluetun/pull/3464)), so a
single hiccup no longer tears the mapping down and the announced port stays
stable. An outage that outlasts the retry window clears the port until the
next successful negotiation, which recovers on its own. See
[41 Common issues](../40-49-troubleshooting/41-common-issues.md).

## Verify

Port forwarding enabled:

```sh
docker compose logs gluetun | grep -i "forwarded port"            # announced port N
docker compose logs acestream | grep "starting outpace"           # engine bound to N
docker compose exec acestream /opt/miniace-outpace/healthcheck.sh
docker compose exec acestream ss -lntup | grep -E "6878|<N>"      # both listening
docker compose exec acestream curl -s http://127.0.0.1:8001/v1/portforward
```

No-port mode:

```sh
docker compose logs acestream | grep "inbound disabled"
docker compose exec acestream ss -lntup | grep -E "6878|8621"
```

In no-port mode only the HTTP API should be listening; there must be no P2P
inbound listener. The listening sockets and matching port numbers check the
local binding. From a machine outside the VPN tunnel, probe
`<VPN-public-IP>:<N>` with `nc -vz <VPN-public-IP> <N>` to check TCP
reachability through a forwarded port. Use the VPN exit address, not the
Docker host's LAN/WAN address. Gluetun manages the forwarded VPN firewall
port; `FIREWALL_INPUT_PORTS` controls the published client-facing HTTP port.

If no port is ever announced, see
[41 Common issues](../40-49-troubleshooting/41-common-issues.md).
