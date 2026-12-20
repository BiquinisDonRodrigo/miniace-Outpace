# 13 Outpace configuration

All configuration lives in `.env` (Compose reads it automatically and passes
it to the engine container) plus `gluetun.env` for VPN settings. Both files are
gitignored; `.env.example` and `gluetun.env.example` are the tracked
templates.

The engine is [outpace 1.5.1](https://github.com/outpace-stream/outpace-engine/blob/v1.5.1/docs/configuration.md).
Every operational `OUTPACE_*` setting from that release is exposed in
[.env.example](../../.env.example), with comments describing effect, units,
default and accepted values. Test-only variables (`OUTPACE_TEST_*`,
`OUTPACE_RUN_*`, `OUTPACE_DHT_COMPARE_*`, `OUTPACE_CAST_LIVE`) are not
exposed. `OUTPACE_EXPERIMENTAL_ACE_COMPAT` is documented only as a deprecated
fallback alias for `OUTPACE_ACE_COMPAT`.

Settings are read once when the `outpace serve` process starts. Recreate the
`acestream` container after changes:

```sh
docker compose up -d acestream
```

There is no settings API. Boolean gates accept exactly `1`, `true`, `0` or
`false`; `*_ALLOW_NON_GLOBAL*` switches enable only on the exact string `1`.
A missing (commented) variable keeps the engine default; a present empty
value can be a configuration error. The defaults below match outpace 1.5.1
except where miniace-Outpace deliberately coordinates a value with Gluetun.

## General and HTTP API

| Variable | Default | Description |
|---|---|---|
| `OUTPACE_DATA_DIR` | `/acestream/outpace` | Persistent identity/cache root. Keep this path with the bundled bind mount. |
| `OUTPACE_BIND` | `0.0.0.0:6878` | HTTP API bind address. The API has no auth and exposes viewer IPs. Changing the port requires updating the Compose port mapping and healthcheck. |
| `OUTPACE_RTMP_BIND` | `127.0.0.1:1935` | RTMP ingest bind address; loopback-only and not published by default. |
| `OUTPACE_METRICS` | `0` | Serve Prometheus metrics at `GET /metrics` when enabled. |
| `OUTPACE_SEED_DEBUG` | unset | Any value, including `0`, enables verbose `[seed-session]` diagnostics; leave unset to disable. |
| `OUTPACE_ALLOWED_HOSTS` | unset | Extra `Host` names the API answers (exact, `*.suffix`, or `*`). Set it for public DNS or Tailscale MagicDNS names. |
| `OUTPACE_HOST_CHECK` | `default` | `default` or `strict`; any other value fails startup. |
| `OUTPACE_ACE_COMPAT` | `1` | Ace HTTP compatibility subset (`/ace/getstream`, `/server/api`). |
| `OUTPACE_COMPAT_ACESTREAM_SERVICES` | `0` | Enable `GET /search` and external stream-name index requests. |
| `OUTPACE_ENABLE_CAST` | `0` | Enable `/cast/*` DLNA/UPnP renderer routes. |
| `OUTPACE_MANAGED_HLS` | `0` | Relay HTTP(S) HLS origins through a bounded local relay. |
| `OUTPACE_HLS_AS_TS` | `0` | Serve HLS origins from `/ace/getstream` as one MPEG-TS body. |
| `OUTPACE_EXPERIMENTAL_ACE_COMPAT` | unset | Deprecated alias read only when `OUTPACE_ACE_COMPAT` is unset. |

## Cache, prebuffer and sessions

| Variable | Default | Description |
|---|---|---|
| `OUTPACE_CACHE_TYPE` | `memory` | Seed-store backend: `memory` or `disk`. |
| `OUTPACE_CACHE_DIR` | `<data>/cache` | Disk-mode cache root (`/acestream/outpace/cache` in this stack). |
| `OUTPACE_SEED_STORE_BYTES` | `134217728` | Per-stream retained piece byte budget (128 MiB). |
| `OUTPACE_SEED_RETENTION_SECS` | `45` | Live reseed age bound in seconds; `0` disables the age bound. |
| `OUTPACE_SEED_TTL_SECS` | `300` | Ownerless seed-registry idle TTL in seconds; `0` disables. |
| `OUTPACE_VOD_DISK_RESERVE_BYTES` | `268435456` | Free space a disk-mode VOD start must leave (256 MiB). |
| `OUTPACE_PREBUFFER_MS` | `30000` | Target live startup queue duration in ms; `0` disables. |
| `OUTPACE_PREBUFFER_BYTES` | `134217728` | Hard startup queue byte ceiling (128 MiB). |
| `OUTPACE_PREBUFFER_TIMEOUT_MS` | `15000` | Deadline after first media byte to reach the target duration. |
| `OUTPACE_PREFETCH_PIECES` | unset | Exact pieces behind live edge to start at; unset derives from target/bitrate. |
| `OUTPACE_SESSION_BUFFER` | `256` | Per-client fan-out channel depth; at least 1. |
| `OUTPACE_MAX_SESSIONS` | `0` (unlimited) | Daemon-wide provider session cap; `0` or unset is unlimited. |

## P2P connectivity, inbound and seeding

| Variable | Default | Description |
|---|---|---|
| `OUTPACE_ENABLE_INBOUND` | `1` | Inbound peer serving. Forced to `0` by the supervisor when Gluetun reports `VPN_PORT_FORWARDING=off`. |
| `OUTPACE_ENABLE_SEEDING` | `1` | Reciprocal upload over outbound leech connections. |
| `OUTPACE_MAX_INBOUND` | `64` | Retained inbound connections; `0` acts as `1`. |
| `OUTPACE_MAX_INBOUND_PER_STREAM` | `16` | Admitted connections per canonical stream; `0` restores global-only admission. |
| `OUTPACE_MAX_ACTIVE_UPSTREAMS` | `4` | Active upstream peers per live follower (max 256). |
| `OUTPACE_MAX_PARALLEL_CONNECT` | `12` | Peer connect race batch size (max 1024). |
| `OUTPACE_MAX_UNCHOKED` | `8` | Stable desired unchokes per served key. |
| `OUTPACE_ADOPT_INBOUND` | `0` | Adopt one inbound peer as upstream while inbound serving is on. |
| `OUTPACE_MAX_PIECE_ADVANCE` | `256` | Max pieces scheduled in one forward step (max 16384). |
| `OUTPACE_MAX_REASM_PIECES_AHEAD` | `512` | Max pieces accepted ahead of the emit cursor (max 65536). |
| `OUTPACE_PEER_LISTEN` | unset / managed | Inbound listener. The supervisor sets `0.0.0.0:<port>` when port forwarding is `on` or `static`; ignored with inbound off. |
| `OUTPACE_ENABLE_PORT_MAPPING` | `0` | Forced to `0` by Compose: Gluetun owns NAT-PMP/UPnP. |
| `OUTPACE_PORT_MAP_BACKEND` | `auto` | Only relevant if engine port mapping is enabled (`auto`, `upnp`, `natpmp`, `none`). |
| `OUTPACE_PORT_MAP_EXTERNAL_PORT` | unset | Optional external port requested from the gateway when mapping is enabled. |

## Timeouts and recovery

| Variable | Default | Description |
|---|---|---|
| `OUTPACE_REQUEST_TIMEOUT_MS` | `1500` | Per-piece request timeout; must be lower than the stale-upstream timeout. |
| `OUTPACE_REQUEST_CHECK_INTERVAL_MS` | `1000` | Request timeout sweep interval; must be at most the request timeout. |
| `OUTPACE_STALE_UPSTREAM_TIMEOUT_MS` | `12000` | Whole-upstream no-progress timeout before reconnecting. |

## HLS and timeshift

| Variable | Default | Description |
|---|---|---|
| `OUTPACE_HLS_SEGMENT_DURATION_MS` | `5000` | Requested PCR-timed HLS segment duration. |
| `OUTPACE_HLS_SEGMENT_PACKETS` | `65536` | MPEG-TS packet ceiling per segment and fallback cut. |
| `OUTPACE_HLS_WINDOW_SEGMENTS` | `8` | Retained HLS live window size. |
| `OUTPACE_HLS_STARTUP_SEGMENTS` | `6` | Completed segments before a new HLS playlist is ready; `0` behaves as `1`. |
| `OUTPACE_HLS_STARTUP_TIMEOUT_MS` | `45000` | Maximum HLS playlist startup wait; at least the segment duration. |
| `OUTPACE_HISTORY_SECONDS` | `0` | Retained HLS replay/timeshift span (max 3600); `0` disables. |
| `OUTPACE_HISTORY_BYTES` | `134217728` | Retained-history budget per HLS source (min 188). |
| `OUTPACE_HISTORY_TOTAL_BYTES` | `268435456` | Shared retained-history budget; at least `OUTPACE_HISTORY_BYTES`. |

## Live audio normalization

| Variable | Default | Description |
|---|---|---|
| `OUTPACE_HLS_AUDIO_NORMALIZE` | `false` | Convert selected audio for live HLS only. |
| `OUTPACE_LIVE_AUDIO_NORMALIZE` | `false` | Normalize one shared live source before TS, HLS and support fanout. |
| `OUTPACE_FFMPEG_PATH` | `ffmpeg` | Executable path/name resolved at startup; only read when normalization is enabled. |

The stock image does **not** install FFmpeg. Enabling normalization
requires an operator-built image containing an FFmpeg binary with MPEG-TS
mux/demux, native AAC encoding, MP2/MP3/AC3 decoding and pipe support.

## Discovery, catalog and resolvers

| Variable | Default | Description |
|---|---|---|
| `OUTPACE_ACE_PEERS` | unset | Comma-separated bootstrap peer list for the live path. |
| `OUTPACE_TRACKERS` | built-in public tracker | Trackers minted into fresh broadcast descriptors; setting it replaces the default list (max 64). |
| `OUTPACE_TRACKER_ALLOW_NON_GLOBAL` | `0` | Exact `1` allows announcing to private/LAN/loopback trackers. |
| `OUTPACE_ALLOW_NON_GLOBAL_TRANSPORT` | `0` | Exact `1` allows transport-descriptor fetches from private/LAN/loopback hosts; metadata/link-local stays blocked. |
| `OUTPACE_CATALOG_HOSTS` | built-in four hosts | Ordered `host[:port]` catalog endpoints (max 8). |
| `OUTPACE_DESCRIPTOR_FALLBACK_ENTRIES` | `64` | Live content ids keeping their last good catalog descriptor (0–512). |
| `OUTPACE_BEP9_CONTENT_ID_FALLBACK` | `0` | Raw-hash BEP-9 content-id fallback after catalog failure. |
| `OUTPACE_RESOLVERS` | unset | Optional open resolvers after the catalog (https URLs, max 4, with token-file/token-env/trust/attesters options or `file://` bundles). |
| `OUTPACE_RESOLVER_ATTESTERS` | unset | Trusted resolver attestation keys (comma-separated 64-hex ed25519 public keys). |
| `OUTPACE_RESOLVER_BIND` | unset | Serve `/v1` resolver relay on this address; unset keeps it off. |
| `OUTPACE_RESOLVER_RATE` | `120` | Names per minute per token (32–100000). |
| `OUTPACE_RESOLVER_CACHE_ENTRIES` | `1024` | Resolver-relay cache entries (0–16384). |
| `OUTPACE_RESOLVER_TOKENS` | unset | Comma-separated relay tokens. |
| `OUTPACE_RESOLVER_TOKENS_FILE` | unset | Token file, one per line. |
| `OUTPACE_RESOLVER_ATTESTATION_KEY_FILE` | unset | 64-hex ed25519 seed file used to attest content-id answers. |

## Private peer mode and proxy

| Variable | Default | Description |
|---|---|---|
| `OUTPACE_PRIVATE_PEERS` | unset | Outbound-only private peer mode allowlist (bounded IPv4 endpoints, max 256); unset preserves public mode. |
| `OUTPACE_PRIVATE_DESCRIPTORS` | unset | Operator-owned local descriptor alias/path JSON admitted in private mode. |
| `OUTPACE_PROXY` | unset | Optional SOCKS5 endpoint `socks5://[user:password@]host:port` (`socks5h://` accepted). |
| `OUTPACE_PROXY_MODE` | `off` | `off`, `on` or `fallback`; `on`/`fallback` require `OUTPACE_PROXY` and conflict with inbound/port mapping. |

## Broadcasting and support operation

| Variable | Default | Description |
|---|---|---|
| `OUTPACE_BROADCAST_OPTIONS` | `{}` | Named startup broadcast profile JSON map (max 64 names, 256 KiB). |
| `OUTPACE_BROADCAST_SOURCES` | `{}` | Startup source JSON map (max 64 names); URLs may contain secrets. |
| `OUTPACE_BROADCAST_KEY_NAMES` | `0` | Give every broadcast a self-certifying `key:` name. |
| `OUTPACE_BROADCAST_CATALOG_REGISTER` | `0` | Register public broadcasts with the AceStream catalog. |
| `OUTPACE_ALLOW_NON_GLOBAL_BROADCAST_SOURCE` | `0` | Exact `1` allows private/CGNAT/ULA broadcast source addresses. |
| `OUTPACE_SUPPORT_SOURCES` | unset | Opt-in bounded JSON declarations for autonomous public live support; unset is off. |

## SRT ingest (optional upstream build)

| Variable | Default | Description |
|---|---|---|
| `OUTPACE_SRT_BIND` | unset | Numeric SRT listen address (for example `127.0.0.1:9000`); unset disables SRT. |
| `OUTPACE_SRT_PASSPHRASE_FILE` | unset | Required regular passphrase file, owned by the daemon UID with no group/other permissions, not a symlink. |
| `OUTPACE_SRT_LATENCY_MS` | `120` | Receiver latency in ms (20–2000). |
| `OUTPACE_SRT_MAX_CONNECTIONS` | `4` | Accepted SRT connections (1–16), including pending/retiring. |

The official outpace release binary is built **without** the optional `srt`
Cargo feature. Setting `OUTPACE_SRT_BIND` on that binary fails startup. To
use SRT, build outpace with `--features srt` for native Linux and replace the
binary in a custom image; see the upstream [SRT guide](https://github.com/outpace-stream/outpace-engine/blob/v1.5.1/docs/srt-ingest.md).

## AceStream identity camouflage

| Variable | Default | Description |
|---|---|---|
| `OUTPACE_ACESTREAM_IDENTITY` | `0` | Present one official Linux AceStream engine profile; off means the overrides below are not read. |
| `OUTPACE_ACESTREAM_IDENTITY_VERSION` | `3.2.11` | Claimed engine version (`X.Y.Z`, one/two-digit parts). |
| `OUTPACE_ACESTREAM_IDENTITY_PLATFORM` | `linux` | Claimed platform; only `linux` accepted. |
| `OUTPACE_ACESTREAM_IDENTITY_DEVICE_ID` | generated/persisted | 40-hex device id; unset generates and persists one under `OUTPACE_DATA_DIR/acestream-device-id` (mode 0600). |
| `OUTPACE_ACESTREAM_IDENTITY_HARDWARE_KEY` | derived from `/proc/meminfo` | 40-hex hardware key; must be set if `MemTotal` cannot be read. |
| `OUTPACE_ACESTREAM_IDENTITY_ASN` | unset | Autonomous system number; set both ASN and country or neither. |
| `OUTPACE_ACESTREAM_IDENTITY_COUNTRY` | unset | ISO 3166 alpha-2 country; set both ASN and country or neither. |
| `OUTPACE_ACESTREAM_IDENTITY_USER_AGENT` | engine default | User-Agent for outbound HTTP while camouflage is on (1–256 printable ASCII). |

## miniace-Outpace integration

| Variable | Default | Description |
|---|---|---|
| `ACESTREAM_HTTP_PORT` | `6878` | Host port published through Gluetun for the engine API. Container port follows `OUTPACE_BIND` (6878 by default). |
| `PORT_WATCH_INTERVAL_S` | `10` | Seconds between checks of the active forwarded/static port; ignored in `off` mode. |
| `TZ` | `Europe/Madrid` | Timezone for the containers (logs). |

The supervisor sets or overrides these at engine launch:

- `OUTPACE_PEER_LISTEN=0.0.0.0:<port>` when `VPN_PORT_FORWARDING=on` (Gluetun-announced port) or `static` (fixed provider-assigned port);
- `OUTPACE_ENABLE_INBOUND=0` and no port waiting when `VPN_PORT_FORWARDING=off`;
- `OUTPACE_ENABLE_PORT_MAPPING=0` always (Gluetun owns NAT-PMP/UPnP).

`OUTPACE_BIND`, `OUTPACE_DATA_DIR`, `OUTPACE_RTMP_BIND` and
`OUTPACE_ACE_COMPAT` have Compose defaults if missing from `.env`, but remain
overridable. `OUTPACE_ENABLE_PORT_MAPPING` is fixed to `0` by Compose.
Changing `OUTPACE_BIND` to another container port requires updating the
Compose port mapping and healthcheck.

## Engine behavior

- **No settings API.** Everything is configured through `OUTPACE_*`.
- **Upload-first by default.** `OUTPACE_ENABLE_INBOUND=1` and
  `OUTPACE_ENABLE_SEEDING=1` make outpace a full P2P participant; with
  `VPN_PORT_FORWARDING=off` inbound serving is forced off.
- **No bundled playlists.** The engine serves streams; an external project
  handles playlist generation.
- **Port mapping** is owned by Gluetun. The engine's `OUTPACE_ENABLE_PORT_MAPPING`
  is always disabled.

Upstream references:
[configuration](https://github.com/outpace-stream/outpace-engine/blob/v1.5.1/docs/configuration.md),
[live audio](https://github.com/outpace-stream/outpace-engine/blob/v1.5.1/docs/live-audio.md),
[timeshift](https://github.com/outpace-stream/outpace-engine/blob/v1.5.1/docs/timeshift.md),
[SRT](https://github.com/outpace-stream/outpace-engine/blob/v1.5.1/docs/srt-ingest.md),
[private peer mode](https://github.com/outpace-stream/outpace-engine/blob/v1.5.1/docs/private-peer-mode.md),
[support operation](https://github.com/outpace-stream/outpace-engine/blob/v1.5.1/docs/support-operation.md),
[native API](https://github.com/outpace-stream/outpace-engine/blob/v1.5.1/docs/native-api.md).
