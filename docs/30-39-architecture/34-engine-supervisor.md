# 34 Engine supervisor

`images/outpace/outpace.sh` contains the supervisor logic used by
`entrypoint.sh` and `healthcheck.sh`. It defines variables and functions only;
sourcing it has no side effects.

## Functions

| Function | Role |
|---|---|
| `validate_outpace_config` | Rejects malformed integration values (`OUTPACE_BIND` port, cache type, watch interval, missing binary) |
| `outpace_alive` | Runs `outpace healthcheck --addr "$OUTPACE_BIND" --timeout 3` |
| `query_gluetun_vpn_status` | Reads `GET /v1/vpn/status`; marks the control API as seen |
| `query_gluetun_port` | Resolves the announced port (control API → status file fallback only after API seen) |
| `read_port_forwarding_mode` | Reads `on`/`off` from the shared Gluetun state file |
| `outpace_pids` / `stop_engine` / `sweep_engine_leftovers` | Process management via `/proc` (the image ships no `ps`) |
| `start_outpace` | Spawns `outpace serve` with integration overrides described in [32](32-p2p-port-forwarding.md) |
| `start_engine` | Supervisor loop: wait for Gluetun, resolve mode/port, spawn, readiness probe, backoff on crashes |
| `port_watch_loop` | In port-forwarding mode, detects rotations and stops the engine to force rebind |
| `engine_init` | Validates integration config, creates data/cache dirs, clears per-run state files |

## Process lifecycle

`entrypoint.sh` sources the library, runs `engine_init`, starts `start_engine`
and `port_watch_loop` in the background, and waits. On `SIGTERM`/`SIGINT` it
kills both loops, stops outpace gracefully (TERM then KILL after 10 s), and
exits. `init: true` in Compose reaps orphaned processes.

The container healthcheck runs `healthcheck.sh`, which sources the same
library and calls `outpace_alive`. It succeeds only when outpace answers
`/healthz`; while the supervisor waits for the VPN or a port, the container is
reported as unhealthy.

## Integration overrides

The supervisor never re-implements outpace validation for `OUTPACE_*`
settings: it passes the `.env` environment to `outpace serve` and lets the
engine reject its own invalid values. It only coordinates values owned by
Gluetun:

- `OUTPACE_PEER_LISTEN` when `VPN_PORT_FORWARDING=on`;
- `OUTPACE_ENABLE_INBOUND=0` when `VPN_PORT_FORWARDING=off`;
- `OUTPACE_ENABLE_PORT_MAPPING=0` always.

`OUTPACE_BIND`, `OUTPACE_DATA_DIR` and `OUTPACE_CACHE_TYPE`/`OUTPACE_CACHE_DIR`
are read by the supervisor for health probing and directory creation. They are
overridable from `.env` with Compose defaults.
