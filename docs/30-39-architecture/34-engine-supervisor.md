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
| `query_gluetun_port` | Resolves the announced port for mode `on` (control API → status file fallback only after API seen) |
| `query_static_port` | Reads and validates `/tmp/gluetun/static_port` for mode `static` |
| `current_forwarded_port` | Returns the current port for an inbound-capable mode (`on` → API/file, `static` → static file) |
| `read_port_forwarding_mode` | Reads `on`/`off`/`static` from the shared Gluetun state file |
| `outpace_pids` / `stop_engine` / `sweep_engine_leftovers` | Process management via `/proc` (the image ships no `ps`) |
| `start_outpace` | Spawns `outpace serve --config "$OUTPACE_CONFIG_PATH"` with integration overrides described in [32](32-p2p-port-forwarding.md) |
| `start_engine` | Supervisor loop: wait for Gluetun, resolve mode/port, spawn, readiness probe, backoff on crashes |
| `port_watch_loop` | In `on`/`static` modes, detects port rotations/changes and stops the engine to force rebind |
| `engine_init` | Validates integration config, creates data/cache dirs, logs the resolved config path, clears per-run state files |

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

The supervisor never re-implements outpace validation for `OUTPACE_*` or TOML
settings: it passes the `.env` environment to `outpace serve` and lets the
engine reject its own invalid values (including invalid/unreadable/unknown-key
`outpace.toml` files, which stop startup). It only coordinates values owned by
Gluetun:

- `--config "$OUTPACE_CONFIG_PATH"`, where `OUTPACE_CONFIG_PATH` is
  `OUTPACE_CONFIG` when set and non-empty, otherwise
  `$OUTPACE_DATA_DIR/outpace.toml`;
- `OUTPACE_PEER_LISTEN=0.0.0.0:<port>` and inbound enabled in modes `on` and
  `static`;
- `OUTPACE_ENABLE_INBOUND=0` in mode `off`;
- `OUTPACE_ENABLE_PORT_MAPPING=0` always.

The supervisor uses the same resolved config path for every engine launch, so
plain `outpace config check --config "$OUTPACE_CONFIG_PATH"` (with the
mode-specific integration overrides when needed) matches startup. `OUTPACE_*`
variables still override values read from the TOML file. After startup,
outpace 1.6.0 properties that support live changes may be modified over the
unauthenticated HTTP API; this is independent of the supervisor and does not
rewrite `.env`. See [13 Outpace configuration](../10-19-getting-started/13-outpace-configuration.md).

Mode `on` resolves the port through `/v1/portforward`; mode `static` reads
`/tmp/gluetun/static_port` and never queries `/v1/portforward`, because
Gluetun runs with native port forwarding disabled in that mode. Modes `off`
and `static` wait until the Gluetun VPN reports `running` before starting
outpace.

`OUTPACE_BIND`, `OUTPACE_DATA_DIR`, `OUTPACE_CONFIG` and
`OUTPACE_CACHE_TYPE`/`OUTPACE_CACHE_DIR` are read by the supervisor for health
probing, directory creation and config resolution. They are overridable from
`.env` with Compose defaults.
