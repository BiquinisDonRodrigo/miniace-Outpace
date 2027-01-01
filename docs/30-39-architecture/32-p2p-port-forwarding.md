# 32 P2P port forwarding

AceStream is a P2P protocol: accepting inbound connections improves peer
participation. Not every VPN provider offers a forwarded inbound port, and
providers expose it in different ways. Gluetun and its wrapper abstract this
through `VPN_PORT_FORWARDING` in `gluetun.env`:

- `VPN_PORT_FORWARDING=on` — Gluetun-native port forwarding (ProtonVPN, PIA,
  PrivateVPN, Perfect Privacy, …). Gluetun negotiates the port and announces
  it; the engine binds only the announced port and follows rotations.
- `VPN_PORT_FORWARDING=static` — fixed port assigned by the provider (for
  example AirVPN), configured as `VPN_PORT_FORWARDING_STATIC_PORT=<port>`.
  The wrapper publishes the port and allows it on the tunnel firewall; the
  engine binds it once the VPN is running.
- `VPN_PORT_FORWARDING=off` — no inbound listener. The engine runs
  outbound-only with inbound serving disabled (`OUTPACE_ENABLE_INBOUND=0`)
  and never waits for a port.

There is no fallback to a hard-coded port (e.g. 8621) and no port mapping by
outpace itself. A temporary loss of the port in modes `on`/`static` stops the
engine and waits for a valid port; it never switches automatically to no-port
mode. Changing the mode or the static port requires recreating `gluetun` and
`acestream` (`docker compose up -d`) so the state files and the engine
restart together.

## How the mode and static port are resolved

`gluetun/entrypoint.sh` runs before the official `/gluetun-entrypoint`:

- For `on`/`off`, it writes the normalized value to
  `/tmp/gluetun/port_forwarding` and removes any stale
  `/tmp/gluetun/static_port`.
- For `static`, it validates `VPN_PORT_FORWARDING_STATIC_PORT` as a decimal
  port `1..65535`, writes `static` to `/tmp/gluetun/port_forwarding` and the
  port to `/tmp/gluetun/static_port` (both atomically), exports
  `VPN_PORT_FORWARDING=off` for Gluetun so Gluetun does not start a native
  port forwarder, and appends the port to `FIREWALL_VPN_INPUT_PORTS`
  (preserving existing comma-separated entries and avoiding duplicates). Then
  it executes `/gluetun-entrypoint`.
- Invalid mode values or a missing/invalid static port fail fast with an
  error in the Gluetun logs and write `invalid` to `port_forwarding`.

The engine reads the mode only after the Gluetun control API answers, so a
file left from a previous run cannot be trusted before Gluetun has started in
this run.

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

In `static` mode, `query_static_port()` reads `/tmp/gluetun/static_port`
directly. Gluetun's `/v1/portforward` is never consulted in that mode, since
Gluetun is intentionally running with port forwarding disabled and would
answer `0`. `/v1/vpn/status` is used to know when the tunnel reports
`running`; `off` and `static` wait for this before starting outpace, while
`on` waits for an announced port as before. `query_gluetun_port` values are
cached in `$STATE_DIR/gluetun_p2p_port` (`/tmp/miniace-outpace/`); the port
the engine is currently bound to is kept in `$STATE_DIR/active_p2p_port`.
These state files and the API-seen marker are cleared on every container
start.

## Supervision

`start_engine` spawns `outpace serve` with the container environment from
`.env`, overriding only integration values:

- `VPN_PORT_FORWARDING=on`:
  - `OUTPACE_PEER_LISTEN=0.0.0.0:<announced-port>`;
  - `OUTPACE_ENABLE_INBOUND` remains as configured in `.env` (default 1);
  - `OUTPACE_ENABLE_PORT_MAPPING=0`.
- `VPN_PORT_FORWARDING=static`:
  - waits for the VPN status `running` and a valid `/tmp/gluetun/static_port`;
  - `OUTPACE_PEER_LISTEN=0.0.0.0:<static-port>`;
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
  rotation or static-port change respawn immediately.
- Startup configuration comes from the environment, the TOML file passed with
  `--config` and these integration overrides. Outpace 1.8.0 also exposes an
  unauthenticated runtime settings API; the supervisor does not call it. Mode,
  peer listener, inbound and port-mapping overrides are reapplied on every
  restart and a `POST /engine/reload` or `PATCH /properties` can change
  reloadable/live properties while the process runs. Protect the API port;
  explicit `.env` values still win on the next start.

## Rotation watcher

`port_watch_loop` polls every `PORT_WATCH_INTERVAL_S` (default 10 s):

- In mode `on`, when the announced port differs from `active_p2p_port`, it
  stops the engine and the supervisor respawns it bound to the new port. When
  Gluetun stops announcing a port entirely, the watcher also stops the engine;
  the supervisor then waits until a port is announced again, so the engine
  never keeps binding a port the VPN no longer forwards. In-flight streams are
  interrupted for a few seconds.
- In mode `static`, it re-reads `/tmp/gluetun/static_port`; if the file
  changes to another valid port or disappears, it stops the engine so the
  supervisor rebinds or waits. Static ports do not rotate on their own; a
  change only comes from editing `gluetun.env` and recreating the services.
- When `VPN_PORT_FORWARDING=off`, the watcher does nothing.

## Firewall handling in static mode

Gluetun-native providers allow the forwarded port themselves through their
port-forwarding provider code. Static providers do not have that code, so the
wrapper exports `FIREWALL_VPN_INPUT_PORTS` with the configured port appended
before starting Gluetun. Gluetun's firewall then permits inbound connections
to that port on the VPN interface (`tun0`), while `FIREWALL_INPUT_PORTS`
(Compose-owned, default `6878`) remains the LAN-facing HTTP API allowance.
The wrapper preserves any existing `FIREWALL_VPN_INPUT_PORTS` entries and
does not add duplicate values.

## Announced port and the TVBus ports

Outpace 1.7.0 changed how the engine announces its port. When automatic port
mapping is enabled it announces the external port the router assigned, also
when it changes, and with inbound serving off it no longer tells peers about a
closed port; cancelling a pending announce when the advertised port changes
and stopping announces for the old port are part of the same fix. Those
changes are mostly inert in this stack: Compose pins
`OUTPACE_ENABLE_PORT_MAPPING=0` because Gluetun owns NAT-PMP, and the
supervisor sets `OUTPACE_PEER_LISTEN` to the forwarded port, so the announced
port equals the listener. The "no closed port is announced" rule matches the
`VPN_PORT_FORWARDING=off` mode, where the supervisor forces
`OUTPACE_ENABLE_INBOUND=0`.

TVBus (`OUTPACE_ENABLE_TVBUS=1`) does not use the forwarded port. Each channel
opens its own random UDP port, and the same TCP port when it accepts
connections, on the address of `OUTPACE_PEER_LISTEN`; nothing is forwarded and
there is no port mapping for them. Outbound UDP passes through the VPN tunnel
and replies return by conntrack, while inbound TVBus TCP is blocked by
Gluetun's VPN firewall because only the forwarded port (and the static port in
`static` mode) is allowed on `tun0`. That is expected. See
[24 Advanced configuration](../20-29-operation/24-advanced-configuration.md#tvbus-experimental).

## NAT-PMP renewal hiccups

Gluetun refreshes the NAT-PMP mapping every 45 s for a 60 s lease for
providers that use NAT-PMP. Some gateways occasionally refuse a renewal
datagram; the pinned Gluetun release (v3.41.4) retries refused datagrams like timeouts
([gluetun #3464](https://github.com/passteque/gluetun/pull/3464)), so a
single hiccup no longer tears the mapping down and the announced port stays
stable. An outage that outlasts the retry window clears the port until the
next successful negotiation, which recovers on its own. See
[41 Common issues](../40-49-troubleshooting/41-common-issues.md).

## Verify

Port forwarding `on`:

```sh
docker compose logs gluetun | grep -i "forwarded port"            # announced port N
docker compose logs acestream | grep "starting outpace"           # engine bound to N
docker compose exec acestream /opt/miniace-outpace/healthcheck.sh
docker compose exec acestream ss -lntup | grep -E "6878|<N>"      # both listening
docker compose exec acestream curl -s http://127.0.0.1:8001/v1/portforward
```

Port forwarding `static`:

```sh
docker compose exec acestream cat /tmp/gluetun/port_forwarding   # static
docker compose exec acestream cat /tmp/gluetun/static_port       # static port N
docker compose logs gluetun | grep -iE "firewall|error"          # port N allowed on tun0
docker compose logs acestream | grep "static forwarded port"     # engine bound to N
docker compose exec acestream ss -lntup | grep -E "6878|<N>"
```

No-port mode (`off`):

```sh
docker compose logs acestream | grep "inbound disabled"
docker compose exec acestream ss -lntup | grep -E "6878|8621"
```

In no-port mode only the HTTP API should be listening; there must be no P2P
inbound listener. The listening sockets and matching port numbers check the
local binding. From a machine outside the VPN tunnel, probe
`<VPN-public-IP>:<N>` with `nc -vz <VPN-public-IP> <N>` to check TCP
reachability through a forwarded/static port. Use the VPN exit address, not
the Docker host's LAN/WAN address. Gluetun manages the VPN input port
allowance; `FIREWALL_INPUT_PORTS` controls the published client-facing HTTP
port.

If no port is ever announced or bound, see
[41 Common issues](../40-49-troubleshooting/41-common-issues.md).
