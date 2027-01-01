# 43 Migration from earlier versions

Earlier versions bundled a third container (Kubo/IPFS), a Python playlist
sync (`sync.py`), a playlist HTTP server on port 8080 and a `data/sources.json`
file. Those components and the fixed ProtonVPN configuration in `.env` were
removed. This guide moves an existing deployment to the current stack.

## 1. Back up current configuration

Keep a private copy of your existing `.env` (it may contain
`WG_PRIVATE_KEY` and `PROTON_COUNTRIES`) and any `data/sources.json`.
`data/` is gitignored and is not touched by the update.

## 2. Move VPN settings to `gluetun.env`

If you used ProtonVPN, create `gluetun.env` from the old credentials:

```dotenv
VPN_SERVICE_PROVIDER=protonvpn
VPN_TYPE=wireguard
WIREGUARD_PRIVATE_KEY=<old WG_PRIVATE_KEY>
SERVER_COUNTRIES=<old PROTON_COUNTRIES, default Netherlands>
VPN_PORT_FORWARDING=on
VPN_PORT_FORWARDING_PROVIDER=protonvpn
PORT_FORWARD_ONLY=on
```

If you use another provider, configure it from the
[Gluetun provider wiki](https://github.com/qdm12/gluetun-wiki/tree/main/setup/providers).
For AirVPN or any provider with a fixed manually assigned port, use
`VPN_PORT_FORWARDING=static` and `VPN_PORT_FORWARDING_STATIC_PORT=<port>`; see
[14 Gluetun configuration](../10-19-getting-started/14-gluetun-configuration.md)
for the complete ProtonVPN and AirVPN recipes. Set `VPN_PORT_FORWARDING=off`
if your provider does not support port forwarding. `gluetun.env` is gitignored
and should be mode `0600` when it contains secrets.

## 3. Replace `.env`

Start from the new template and reapply only the settings you still need:

```sh
cp .env.example .env
```

Variables removed from `.env`:

| Removed variable | Replacement |
|---|---|
| `WG_PRIVATE_KEY`, `PROTON_COUNTRIES` | `gluetun.env` provider settings |
| `PLAYLISTS_PORT`, `SYNC_INTERVAL`, `IPFS_GATEWAY`, `IPFS_FALLBACK_GATEWAYS` | Removed with the playlist/IPFS stack |
| `DOCKER_SUBNET` | Removed; no Kubo/Docker-network service remains |

Optional `OUTPACE_*` tuning from older `.env` files should be checked against
the new [.env.example](../../.env.example) and
[13 Outpace configuration](../10-19-getting-started/13-outpace-configuration.md);
the new template exposes all outpace 1.8.0 settings.

## 4. Recreate the stack

```sh
docker compose pull
docker compose up -d
```

The old `kubo` container is gone with the new Compose file. Only `gluetun`
and `acestream` start.

## 5. Move playlist management out

The engine no longer downloads `sources.json`, resolves `ipns://`/`ipfs://`
origins, rewrites M3U entries or serves port 8080. Configure your external
playlist manager to point entries at:

```text
http://<HOST>:6878/ace/getstream?id=<hash>
```

or the native routes in
[21 HTTP API](../20-29-operation/21-http-api.md). Keep `data/sources.json`
until your external manager is updated, then delete the legacy runtime data:

```sh
rm -rf data/ipfs data/playlists data/sources.json
```

These paths are no longer read by any current container. `data/acestream/outpace/identity.seed`
is preserved, so the engine keeps its node identity.

## 6. Check port forwarding mode

After migration:

```sh
docker compose logs gluetun | grep -iE "forwarded port|firewall|gluetun wrapper"
docker compose logs acestream | grep -E "port-forwarding mode|starting outpace|inbound disabled"
docker compose exec acestream /opt/miniace-outpace/healthcheck.sh
```

- With `VPN_PORT_FORWARDING=on`, the engine should log the announced port and
  bind it.
- With `VPN_PORT_FORWARDING=static`, it should log `static forwarded port`
  and bind `/tmp/gluetun/static_port`.
- With `VPN_PORT_FORWARDING=off`, it should log `inbound disabled` and start
  without waiting for a port.

If you change `VPN_PORT_FORWARDING` later, run `docker compose up -d` to
recreate both services.

## Upgrading from outpace 1.5.x to 1.6.0

1. Back up `data/acestream/outpace/` (at least `identity.seed` and any
   existing `outpace.toml`), plus private `.env` and `gluetun.env`.
2. Check whether an `outpace.toml` already exists in the data directory. The
   new engine reads it at startup; a missing file is fine, but an invalid or
   unreadable one stops startup. The default path in this stack is
   `/acestream/outpace/outpace.toml`.
3. Review who can reach the published HTTP API. In 1.6.0 an unauthenticated
   caller can also change settings with `PATCH /properties` and save them to
   the config file. Keep port 6878 restricted to trusted devices or behind an
   authenticating reverse proxy.
4. Review the new variables in [.env.example](../../.env.example):
   `OUTPACE_CONFIG`, `OUTPACE_DEFAULTS_FILE`, `OUTPACE_MEDIA_CORS_ORIGINS`,
   `OUTPACE_ACE_TS_STARTUP_TIMEOUT_MS` and `OUTPACE_SKIP_REPEATS`. Existing
   1.5.x variables remain valid; `OUTPACE_SESSION_BUFFER` above `1048576` now
   fails startup, and private/CGNAT tracker addresses need
   `OUTPACE_TRACKER_ALLOW_NON_GLOBAL=1` if you actually use them.
5. Update and recreate:

   ```sh
   docker compose pull
   docker compose up -d
   docker compose exec acestream /opt/miniace-outpace/outpace --version
   docker compose exec acestream /opt/miniace-outpace/healthcheck.sh
   ```

6. For a rollback, see [23 Maintenance](../20-29-operation/23-maintenance.md#rollback).
   Move required TOML settings back to `.env` first, and delete broadcasts
   before rolling back if you run them.

## Upgrading from outpace 1.6.0 to 1.8.0

This jumps two minor releases, 1.7.0 and 1.8.0. Both are layout-compatible:
no variable or property was removed and no default changed.

1. Back up `data/acestream/outpace/` (at least `identity.seed` and any
   existing `outpace.toml`), plus private `.env` and `gluetun.env`.
2. `OUTPACE_ENABLE_TVBUS` is the only new variable. It is off by default and
   adds the experimental TVBus provider; leave it at `0` unless you want
   public TVBus channels. It requires `outpace.toml`/`.env` to have no
   `OUTPACE_PRIVATE_PEERS` set, because private peer mode refuses to start
   with TVBus on. See
   [24 Advanced configuration](../20-29-operation/24-advanced-configuration.md#tvbus-experimental).
3. An existing `outpace.toml` stays valid: no property was removed and the
   configuration file format is unchanged. Validate it after updating with
   `outpace config check`.
4. Behavioral change to know about: since 1.7.0 a stream with no viewers, HLS
   clients or leases left is torn down 30 to 60 seconds after the last one
   leaves, instead of 0 to 30. If your source allows only one stream at a
   time, wait for it or stop it with `DELETE /streams/ace/<id>`.
5. API replies only gained fields (`cushion`, `delivery_ms`,
   `unanswered_timeouts`, `recovery.skipped_behind_live`); no route or field
   was removed. See [21 HTTP API](../20-29-operation/21-http-api.md).
6. Update and recreate:

   ```sh
   docker compose pull
   docker compose up -d
   docker compose exec acestream /opt/miniace-outpace/outpace --version
   docker compose exec acestream /opt/miniace-outpace/healthcheck.sh
   ```

   The version must report `outpace 1.8.0`.
7. For a rollback, see [23 Maintenance](../20-29-operation/23-maintenance.md#rollback).
   If you set `tvbus.enabled` in `outpace.toml`, remove it before starting
   1.7.0, because 1.7.0 does not know that property and an unknown key stops
   the engine. Delete broadcasts before rolling back if you run them.
