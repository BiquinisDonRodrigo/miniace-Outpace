# 13 Outpace configuration

VPN configuration lives in `gluetun.env`. Engine configuration has three
sources:

- `.env` (Compose reads it automatically and passes its variables to the
  `acestream` container);
- an optional TOML file, by default `data/acestream/outpace/outpace.toml`
  (`/acestream/outpace/outpace.toml` in the container), or the path in
  `OUTPACE_CONFIG` when set;
- the unauthenticated runtime settings API for properties that support live
  changes (`GET/PATCH /properties`, `POST /properties/save`,
  `POST /engine/reload`).

All files are gitignored; `.env.example` and `gluetun.env.example` are the
tracked templates.

The engine is [outpace 1.8.0](https://github.com/outpace-stream/outpace-engine/blob/v1.8.0/docs/configuration.md).
Every operational `OUTPACE_*` setting from that release is exposed in
[.env.example](../../.env.example), with comments describing effect, units,
default and accepted values. Test-only variables (`OUTPACE_TEST_*`,
`OUTPACE_RUN_*`, `OUTPACE_DHT_COMPARE_*`, `OUTPACE_CAST_LIVE`) are not
exposed. `OUTPACE_EXPERIMENTAL_ACE_COMPAT` is documented only as a deprecated
fallback alias for `OUTPACE_ACE_COMPAT`.

## Configuration layers and precedence

At startup, outpace merges these layers from lowest to highest priority:

1. built-in defaults;
2. the optional distribution defaults file named by `OUTPACE_DEFAULTS_FILE`
   (the upstream image's defaults file is not copied into this image);
3. the TOML engine config file (`OUTPACE_CONFIG`, or the stack default
   `/acestream/outpace/outpace.toml`);
4. `OUTPACE_*` environment variables, including those from `.env`;
5. `--set PATH=VALUE` CLI options (not used by the supervisor).

An explicit environment variable therefore hides the same property in the
config file. A missing config file is an empty layer; an unreadable, invalid
or unknown-key TOML file stops startup and names the key and line. The
supervisor passes `--config` to `outpace serve` using the same resolved path.

Apply changes according to their source:

```sh
# .env changes require recreating the container:
docker compose up -d acestream

# outpace.toml is read at process start; restart the container:
docker compose restart acestream

# Inspect the effective value and its source layer:
docker compose exec acestream sh -c \
  'outpace config show --config "${OUTPACE_CONFIG:-$OUTPACE_DATA_DIR/outpace.toml}"'

# Validate the same configuration without starting the engine:
docker compose exec acestream sh -c \
  'outpace config check --config "${OUTPACE_CONFIG:-$OUTPACE_DATA_DIR/outpace.toml}"'
```

When validating a specific port-forwarding mode, include the supervisor's
integration overrides, for example in `off` mode:
`OUTPACE_ENABLE_INBOUND=0 OUTPACE_ENABLE_PORT_MAPPING=0 outpace config check ...`.
The live API can validate properties through `GET /properties` and
`PATCH /properties`; changes over HTTP are lost on restart unless persisted
with `POST /properties/save`. Because saved values go to the config file, an
explicit variable in `.env` still wins after the next start. Some properties
apply immediately, some to new sessions/requests, some on `POST /engine/reload`
or `SIGHUP`, and some require a restart. `GET /properties` and
`outpace config schema` expose each property's path and application mode.

Boolean gates accept exactly `1`, `true`, `0` or `false`;
`*_ALLOW_NON_GLOBAL*` switches enable only on the exact string `1`. A missing
(commented) variable keeps the engine default; a present empty value can be a
configuration error. The Default column in the outpace tables below lists
upstream outpace 1.8.0 defaults; the miniace-Outpace integration table lists
stack defaults. The tracked `.env.example` deliberately tunes some peer and store
values for this stack (`OUTPACE_BIND=0.0.0.0:6878`,
`OUTPACE_SEED_STORE_BYTES=1073741824`, `OUTPACE_SEED_RETENTION_SECS=0`,
`OUTPACE_MAX_INBOUND=4096`, `OUTPACE_MAX_INBOUND_PER_STREAM=512`,
`OUTPACE_MAX_ACTIVE_UPSTREAMS=256`, `OUTPACE_MAX_PARALLEL_CONNECT=64`,
`OUTPACE_MAX_UNCHOKED=64`, `OUTPACE_MAX_PIECE_ADVANCE=1024` and
`OUTPACE_MAX_REASM_PIECES_AHEAD=2048`); check `.env.example` for the values
that are actually shipped.

## General and HTTP API

| Variable | Default | Description |
|---|---|---|
| `OUTPACE_CONFIG` | `/acestream/outpace/outpace.toml` in this stack | Engine TOML config path. Unset or empty uses `$OUTPACE_DATA_DIR/outpace.toml`; a missing file is fine. |
| `OUTPACE_DEFAULTS_FILE` | unset | Optional distribution defaults TOML ranked above built-in defaults and below `OUTPACE_CONFIG`; a configured missing file fails startup. |
| `OUTPACE_DATA_DIR` | `/acestream/outpace` | Persistent identity/cache root. Keep this path with the bundled bind mount. |
| `OUTPACE_BIND` | `0.0.0.0:6878` (upstream `127.0.0.1:6878`) | HTTP API bind address. The API has no auth, exposes viewer IPs and in 1.8.0 allows changing settings. Changing the port requires updating the Compose port mapping and healthcheck. |
| `OUTPACE_RTMP_BIND` | `127.0.0.1:1935` | RTMP ingest bind address; loopback-only and not published by default. |
| `OUTPACE_METRICS` | `0` | Serve Prometheus metrics at `GET /metrics` when enabled. |
| `OUTPACE_SEED_DEBUG` | unset | Any value, including `0`, enables verbose `[seed-session]` diagnostics; leave unset to disable. |
| `OUTPACE_ALLOWED_HOSTS` | unset | Extra `Host` names the API answers (exact, `*.suffix`, or `*`). Set it for public DNS or Tailscale MagicDNS names. |
| `OUTPACE_HOST_CHECK` | `default` | `default` or `strict`; any other value fails startup. |
| `OUTPACE_MEDIA_CORS_ORIGINS` | unset | Exact browser origins (max 16) allowed to read native media routes cross-origin; `GET`/`HEAD`/`OPTIONS` media only, never JSON or state-changing routes. |
| `OUTPACE_ACE_COMPAT` | `1` | Ace HTTP compatibility subset (`/ace/getstream`, `/server/api`). |
| `OUTPACE_COMPAT_ACESTREAM_SERVICES` | `0` | Enable `GET /search` and external stream-name index requests. |
| `OUTPACE_ENABLE_CAST` | `0` | Enable `/cast/*` DLNA/UPnP renderer routes. |
| `OUTPACE_MANAGED_HLS` | `0` | Relay HTTP(S) HLS origins through a bounded local relay. |
| `OUTPACE_HLS_AS_TS` | `0` | Serve HLS origins from `/ace/getstream` as one MPEG-TS body. |
| `OUTPACE_ACE_TS_STARTUP_TIMEOUT_MS` | `0` (disabled) | Direct `/ace/getstream` first-media deadline in ms (`0..600000`); expiry or EOF returns retryable HTTP `503` with `Retry-After: 1`. |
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
| `OUTPACE_SKIP_REPEATS` | `1` | Leave out live video the emitter sends a second time; `0` passes duplicates through. |
| `OUTPACE_SESSION_BUFFER` | `256` | Per-client fan-out channel depth; `1..1048576` (values above `1048576` fail startup). |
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
| `OUTPACE_ENABLE_TVBUS` | `0` | Adds the experimental `tvbus` provider, which plays public, unencrypted TVBus channels at `/streams/tvbus/<id>.ts` and `.m3u8`. Strict boolean; applies on restart. Each channel uses a random UDP port (and the same TCP port when it accepts connections) on the `OUTPACE_PEER_LISTEN` address: there is nothing to forward and Gluetun does not map them, so inbound TVBus TCP stays blocked by the VPN firewall. The broker request usually travels over plain HTTP. Private peer mode refuses to start with it on, and the AceStream-compatible API, VOD, search and support sources do not accept TVBus channels. See [24 Advanced configuration](../20-29-operation/24-advanced-configuration.md#tvbus-experimental). |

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
| `OUTPACE_TRACKER_ALLOW_NON_GLOBAL` | `0` | Exact `1` allows announcing to private/LAN/loopback/shared/reserved trackers and accepting the non-global peer addresses those trackers return (for example a private tracker on Tailscale `100.64.x.x`). |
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
binary in a custom image; see the upstream [SRT guide](https://github.com/outpace-stream/outpace-engine/blob/v1.8.0/docs/srt-ingest.md).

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

- `--config "$OUTPACE_CONFIG"` when set, otherwise
  `--config "$OUTPACE_DATA_DIR/outpace.toml"`;
- `OUTPACE_PEER_LISTEN=0.0.0.0:<port>` when `VPN_PORT_FORWARDING=on` (Gluetun-announced port) or `static` (fixed provider-assigned port);
- `OUTPACE_ENABLE_INBOUND=0` and no port waiting when `VPN_PORT_FORWARDING=off`;
- `OUTPACE_ENABLE_PORT_MAPPING=0` always (Gluetun owns NAT-PMP/UPnP).

`OUTPACE_BIND`, `OUTPACE_DATA_DIR`, `OUTPACE_RTMP_BIND` and
`OUTPACE_ACE_COMPAT` have Compose defaults if missing from `.env`, but remain
overridable. `OUTPACE_ENABLE_PORT_MAPPING` is fixed to `0` by Compose.
Changing `OUTPACE_BIND` to another container port requires updating the
Compose port mapping and healthcheck.

## Engine behavior

- **Runtime settings API is unauthenticated.** `GET/PATCH /properties`,
  `POST /properties/save` and `POST /engine/reload` are reachable by anyone
  who can reach `OUTPACE_BIND`. Protect the published port accordingly.
- **Startup settings converge on `.env`.** Explicit `OUTPACE_*` variables
  override the TOML config file; save runtime changes with
  `POST /properties/save` only if you accept that `.env` can still override
  them on the next start.
- **Upload-first by default.** `OUTPACE_ENABLE_INBOUND=1` and
  `OUTPACE_ENABLE_SEEDING=1` make outpace a full P2P participant; with
  `VPN_PORT_FORWARDING=off` inbound serving is forced off.
- **No bundled playlists.** The engine serves streams; an external project
  handles playlist generation.
- **Port mapping** is owned by Gluetun. The engine's `OUTPACE_ENABLE_PORT_MAPPING`
  is always disabled.

Upstream references:
[configuration](https://github.com/outpace-stream/outpace-engine/blob/v1.8.0/docs/configuration.md),
[properties wiki](https://github.com/outpace-stream/outpace-engine/wiki/Properties),
[property reference](https://github.com/outpace-stream/outpace-engine/wiki/Property-Reference),
[live audio](https://github.com/outpace-stream/outpace-engine/blob/v1.8.0/docs/live-audio.md),
[timeshift](https://github.com/outpace-stream/outpace-engine/blob/v1.8.0/docs/timeshift.md),
[SRT](https://github.com/outpace-stream/outpace-engine/blob/v1.8.0/docs/srt-ingest.md),
[private peer mode](https://github.com/outpace-stream/outpace-engine/blob/v1.8.0/docs/private-peer-mode.md),
[support operation](https://github.com/outpace-stream/outpace-engine/blob/v1.8.0/docs/support-operation.md),
[native API](https://github.com/outpace-stream/outpace-engine/blob/v1.8.0/docs/native-api.md).
