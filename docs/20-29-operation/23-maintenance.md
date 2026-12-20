# 23 Maintenance

## Update

```sh
docker compose pull
docker compose up -d
```

To build the `acestream` image locally instead:

```sh
docker compose up -d --build --pull
```

`data/` (engine identity, descriptor cache, optional disk cache and Gluetun
state) is untouched by updates. The old `data/ipfs/`, `data/playlists/` and
`data/sources.json` from previous versions are no longer used; see
[43 Migration](../40-49-troubleshooting/43-migration.md).

## Logs

```sh
docker compose logs -f acestream     # outpace + engine supervisor
docker compose logs -f gluetun       # VPN, firewall, port forwarding
```

outpace logs to the container's stdout; there is no rotating engine log file
inside the container. Compose caps the `acestream` json-file log at 10 MB
with 3 files.

## Health

The `acestream` healthcheck asks outpace's own `healthcheck` command whether
the configured API answers `/healthz`. The container is healthy only while
the daemon is running; it is reported unhealthy while waiting for the VPN or
a forwarded port.

```sh
docker compose ps
docker compose exec acestream /opt/miniace-outpace/healthcheck.sh
docker compose exec acestream curl -fsS http://127.0.0.1:6878/healthz
```

## Backups

Only user data matters:

| Path | Why |
|---|---|
| `data/acestream/outpace/identity.seed` | outpace node identity (not in git). |
| `data/acestream/outpace/descriptors/` | Optional catalog descriptor fallback cache; rebuilt on demand. |
| `data/acestream/outpace/cache/` | Ephemeral disk cache when enabled; rebuilt on demand. |
| `data/gluetun/` | Runtime Gluetun state and mode flag; recreated automatically. |

Configuration backups: keep `gluetun.env` (contains credentials) and `.env`
private; both are gitignored.

## Cache

Retained pieces are configured with `OUTPACE_CACHE_TYPE` (`memory` by
default, or `disk`), `OUTPACE_SEED_STORE_BYTES` and
`OUTPACE_SEED_RETENTION_SECS`; see
[13 Outpace configuration](../10-19-getting-started/13-outpace-configuration.md).
The budget is per active stream, not a global quota. To clear the on-disk
cache manually:

```sh
docker compose stop acestream
rm -rf data/acestream/outpace/cache/*
docker compose start acestream
```

outpace writes its `.outpace-cache` sentinel on the next disk-mode start.

## Port rotations and VPN changes

When `VPN_PORT_FORWARDING=on`, the port watcher checks for changes every
`PORT_WATCH_INTERVAL_S` (default 10 s) and restarts the engine bound to the
new port; players reconnect on their own. A brief interruption is expected.
In `static` mode the fixed port does not rotate on its own, but the watcher
still re-reads `/tmp/gluetun/static_port` and restarts the engine if it
changes or disappears. In `off` mode there is no port to rotate and the
watcher does not stop the engine.

To change VPN location or provider, edit `gluetun.env` and recreate the
stack:

```sh
docker compose up -d
```

A new server may yield a new forwarded port in `on` mode; the engine rebinds
automatically. For `static` providers, update `VPN_PORT_FORWARDING_STATIC_PORT`
in `gluetun.env` and recreate both services so the wrapper republishes the
port and the firewall rule. Changing `VPN_PORT_FORWARDING` requires recreating
both containers so the engine applies the new mode.
