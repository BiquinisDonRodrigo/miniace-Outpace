# 23 Maintenance

## Update

Before updating, record the current image and back up configuration:

```sh
docker compose images
docker image inspect ghcr.io/biquinisdonrodrigo/miniace-outpace:latest \
  --format '{{.Id}}' > /tmp/miniace-previous-image.txt
install -d /tmp/miniace-config-backup
cp -a .env gluetun.env /tmp/miniace-config-backup/   # if present
cp -a data/acestream/outpace/outpace.toml /tmp/miniace-config-backup/  # if present
```

The active configuration files and engine data live under `data/acestream/`.
With the prebuilt image:

```sh
docker compose pull
docker compose up -d
```

To build the `acestream` image locally instead:

```sh
docker compose build --pull acestream
docker compose up -d
```

After either path, verify the engine version, health and startup configuration:

```sh
docker compose exec acestream /opt/miniace-outpace/outpace --version
docker compose exec acestream /opt/miniace-outpace/healthcheck.sh
docker compose exec acestream curl -fsS http://127.0.0.1:6878/healthz
docker compose logs --tail=100 gluetun acestream
docker compose exec acestream sh -c \
  'outpace config check --config "${OUTPACE_CONFIG:-$OUTPACE_DATA_DIR/outpace.toml}"'
```

Then check playback and the port-forwarding mode.

`data/` (engine identity, optional `outpace.toml`, descriptor cache, optional
disk cache and Gluetun state) is untouched by updates. The old `data/ipfs/`,
`data/playlists/` and `data/sources.json` from previous versions are no longer
used; see [43 Migration](../40-49-troubleshooting/43-migration.md).

### Rollback

Use the previous image ID or the previous repository revision when rolling
back, then recreate both services:

```sh
docker tag "$(cat /tmp/miniace-previous-image.txt)" miniace-outpace:rollback
# point docker-compose.yml's acestream image at miniace-outpace:rollback
# (or check out the previous revision and build), then:
docker compose up -d --force-recreate
```

When rolling back from outpace 1.8.0 to 1.7.0:

- remove `tvbus.enabled` from `outpace.toml` (or unset `OUTPACE_ENABLE_TVBUS`)
  before starting 1.7.0: it does not know that property and an unknown key stops
  the engine;
- the 1.8.0-only routes (`/streams/tvbus/...`) return `404` and
  `OUTPACE_ENABLE_TVBUS` is ignored;
- the settings API and the config file format are the same in both releases, so
  settings changed or saved through `/properties` keep applying;
- the API fields added in 1.7.0 and 1.8.0 (`cushion`, `delivery_ms`,
  `unanswered_timeouts`, `skipped_behind_live`) disappear; no existing route or
  field was removed;
- if you run broadcasts, stop and delete each one (`DELETE /broadcast/<name>`)
  before rolling back and create fresh broadcasts afterwards, following the
  upstream [deployment and rollback guide](https://github.com/outpace-stream/outpace-engine/wiki/Deployment#upgrades-and-rollback);
- keep the backed-up `outpace.toml` for a later upgrade.

Rolling back further, from 1.7.0 to 1.5.1:

- 1.5.1 ignores `outpace.toml` and does not accept `--set`; move any required
  TOML settings back to `OUTPACE_*` variables in `.env` first;
- settings changed or saved through the `/properties` API stop applying;
- the routes added in 1.6.0 return `404` and new variables are ignored;
- keep the backed-up `outpace.toml` for a later upgrade, but do not expect
  1.5.1 to validate or read it.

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
| `data/acestream/outpace/outpace.toml` | Optional operator/API-managed engine TOML settings; back it up if you rely on it. |
| `data/acestream/outpace/identity.seed` | outpace node identity (not in git). |
| `data/acestream/outpace/descriptors/` | Optional catalog descriptor fallback cache; rebuilt on demand. |
| `data/acestream/outpace/cache/` | Ephemeral disk cache when enabled; rebuilt on demand. |
| `data/gluetun/` | Runtime Gluetun state and mode flag; recreated automatically. |

Configuration backups: keep `gluetun.env` (contains credentials), `.env` and
any `data/acestream/outpace/outpace.toml` private; `.env` and
`gluetun.env` are gitignored.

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
