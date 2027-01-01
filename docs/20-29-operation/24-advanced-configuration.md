# 24 Advanced configuration

Most outpace features are configured through `OUTPACE_*` variables in `.env`
and/or the optional persistent TOML file; the full reference is
[13 Outpace configuration](../10-19-getting-started/13-outpace-configuration.md)
and [.env.example](../../.env.example). This page highlights the features with
extra operational caveats.

## TOML file and runtime properties

The supervisor resolves an unset/empty `OUTPACE_CONFIG` to
`/acestream/outpace/outpace.toml` (host path
`data/acestream/outpace/outpace.toml`). For example:

```toml
[http]
media_cors_origins = ["https://player.example"]

[compat]
ts_startup_timeout_ms = 10000

[stream]
skip_repeats = true
session_buffer = 512

[stream.hls]
window_segments = 10
```

Missing files are fine, but invalid TOML, unknown keys or wrongly typed values
stop startup. Environment variables in `.env` override the file. Validate and
inspect the merged configuration without starting the engine:

```sh
docker compose exec acestream sh -c \
  'outpace config check --config "${OUTPACE_CONFIG:-$OUTPACE_DATA_DIR/outpace.toml}"'

docker compose exec acestream sh -c \
  'outpace config show --config "${OUTPACE_CONFIG:-$OUTPACE_DATA_DIR/outpace.toml}"'
```

At runtime, `GET /properties` lists properties and their sources,
`PATCH /properties` changes them, `POST /properties/save` writes them to the
config file, and `POST /engine/reload` (or `SIGHUP`) applies reloadable changes
such as listener addresses, port mapping and declared pull/support sources.
Some properties apply immediately, some to new sessions/requests and some only
after a restart; the property schema/API reports the mode. Changes made over
HTTP are discarded on restart unless saved. Saving writes to the TOML file, so
explicit `.env` variables still win on the next start. **The API is
unauthenticated**: anyone reaching the published port can change and persist
settings; protect it with a host firewall or an authenticating reverse proxy.

## Direct TS startup deadline

`OUTPACE_ACE_TS_STARTUP_TIMEOUT_MS` (default `0`, disabled; range
`0..600000` ms) puts a first-media deadline on direct raw live TS requests to
`/ace/getstream`. On timeout or EOF, the route returns a retryable HTTP `503`
with `Retry-After: 1` instead of an open response with no data. See
[the upstream guide](https://github.com/outpace-stream/outpace-engine/wiki/Playing-Streams#direct-ts-startup).

## Repeats and CORS

`OUTPACE_SKIP_REPEATS` (default `1`) drops exact copies of recently sent live
video after broadcaster stalls; set `0` to pass repeated scenes through.

`OUTPACE_MEDIA_CORS_ORIGINS` lists up to 16 exact browser origins allowed to
read native media routes cross-origin. It applies only to media
`GET`/`HEAD`/`OPTIONS`, never to JSON or state-changing routes. The separate
`Host` guard still applies; public names still need `OUTPACE_ALLOWED_HOSTS`.

## VPN providers and port forwarding

Providers with Gluetun-native port forwarding (ProtonVPN, PIA, PrivateVPN,
Perfect Privacy, …) use `VPN_PORT_FORWARDING=on` plus the provider-specific
variables from their Gluetun wiki page.

Providers with a fixed manually assigned port (for example AirVPN) use:

```dotenv
VPN_PORT_FORWARDING=static
VPN_PORT_FORWARDING_STATIC_PORT=<reserved-port>
```

The wrapper allows the static port on the tunnel firewall and outpace binds it
once the VPN is running. See
[14 Gluetun configuration](../10-19-getting-started/14-gluetun-configuration.md)
for complete ProtonVPN and AirVPN recipes.

Providers without port forwarding use `VPN_PORT_FORWARDING=off` in
`gluetun.env`. The supervisor starts outpace once Gluetun reports the VPN
running, forces `OUTPACE_ENABLE_INBOUND=0` and never waits for a forwarded
port. Outbound P2P connections remain active; set `OUTPACE_ENABLE_SEEDING=0`
if you also want to disable reciprocal uploads.

## Private peer mode

Set `OUTPACE_PRIVATE_PEERS` to an IPv4 endpoint allowlist, for example:

```dotenv
OUTPACE_PRIVATE_PEERS=192.0.2.10:8621,192.0.2.20:8621
```

This disables public discovery and advertising. Optional local descriptor
aliases go in `OUTPACE_PRIVATE_DESCRIPTORS`. In private mode the catalog,
resolver relay and broadcast catalog registration are disabled; see the
[upstream guide](https://github.com/outpace-stream/outpace-engine/blob/v1.8.0/docs/private-peer-mode.md).
Private peer mode refuses to start when TVBus is enabled
(`OUTPACE_ENABLE_TVBUS=1`).

## TVBus (experimental)

TVBus is a second peer-to-peer network, experimental in outpace 1.8.0 and off
by default. Set `OUTPACE_ENABLE_TVBUS=1` and recreate the container (the
property applies on restart). The engine then plays public, unencrypted
channels at `/streams/tvbus/<id>.ts` and `/streams/tvbus/<id>.m3u8`, and
`outpace play tvbus://<id>` works. Accounts, access codes and partner channels
are not supported, and the AceStream-compatible API, VOD, search and support
sources do not accept TVBus channels.

Operational caveats in this stack:

- Each channel opens its own random UDP port, and the same TCP port when it
  accepts connections, on the address of `OUTPACE_PEER_LISTEN`. There is
  nothing to forward and Gluetun does not map these ports: outbound UDP leaves
  through the tunnel and replies return by conntrack, while inbound TVBus TCP
  stays blocked because `FIREWALL_VPN_INPUT_PORTS` only opens the forwarded
  port. That is expected, not a bug.
- A firewall that blocks outbound UDP leaves only TCP peers, which are often
  just a few cache servers.
- Playing a channel sends a request to its broker, usually over plain HTTP,
  and then connects to the peers the broker and other peers name; all of them
  see the VPN exit address. While a channel plays, outpace announces it to the
  broker about once a minute.
- With an outbound proxy (`OUTPACE_PROXY`) active, broker requests and peer
  connections go through it, UDP is off and no connections are accepted.
- Uploading follows `OUTPACE_ENABLE_SEEDING`, `OUTPACE_ENABLE_INBOUND` and
  `OUTPACE_SEED_STORE_BYTES` and has no bandwidth cap.

When a channel does not start, the response `code` explains why; `no_peers`
means the channel is offline or none of its peers accepted a connection within
30 seconds. See the upstream
[TVBus guide](https://github.com/outpace-stream/outpace-engine/blob/v1.8.0/docs/wiki/TVBus.md).

## SOCKS5 proxy

Set `OUTPACE_PROXY=socks5://user:password@host:port` and
`OUTPACE_PROXY_MODE=on` or `fallback`. `on` conflicts with
`OUTPACE_ENABLE_INBOUND=1` and port mapping; combine it with a no-port VPN or
`OUTPACE_ENABLE_INBOUND=0`. `fallback` uses direct connections first and
switches to the proxy if a live start finds no peers within 10 s. The proxy
endpoint is never logged with credentials.

## Timeshift and HLS

`OUTPACE_HISTORY_SECONDS` enables bounded in-memory replay for native HLS and
eligible managed TS origins. Budgets are controlled by
`OUTPACE_HISTORY_BYTES` and `OUTPACE_HISTORY_TOTAL_BYTES`. See the upstream
[timeshift guide](https://github.com/outpace-stream/outpace-engine/blob/v1.8.0/docs/timeshift.md).

`OUTPACE_MANAGED_HLS=1` relays HTTP(S) HLS origins through the engine;
`OUTPACE_HLS_AS_TS=1` serves those origins as one MPEG-TS body from
`/ace/getstream`.

## Live audio normalization

Enable only with an image containing FFmpeg:

```dotenv
OUTPACE_HLS_AUDIO_NORMALIZE=1
OUTPACE_LIVE_AUDIO_NORMALIZE=0
OUTPACE_FFMPEG_PATH=/usr/bin/ffmpeg
```

The stock `miniace-outpace` image has no FFmpeg; startup fails if
normalization is enabled without it. See the upstream
[live audio guide](https://github.com/outpace-stream/outpace-engine/blob/v1.8.0/docs/live-audio.md).

## Broadcast and support sources

`OUTPACE_BROADCAST_OPTIONS`, `OUTPACE_BROADCAST_SOURCES`,
`OUTPACE_BROADCAST_KEY_NAMES`, `OUTPACE_BROADCAST_CATALOG_REGISTER` and
`OUTPACE_SUPPORT_SOURCES` are opt-in features. URLs and source definitions may
contain secrets: keep `.env` private. Broadcasting is disabled by default;
`OUTPACE_BROADCAST_CATALOG_REGISTER=1` publishes the transport descriptor to
the catalog operator with no unregister call.

## SRT ingest

SRT settings (`OUTPACE_SRT_*`) require an outpace binary built with
`--features srt`. The official release binary used by the image is built
without it, so setting `OUTPACE_SRT_BIND` on the stock image fails startup.
See the upstream
[SRT guide](https://github.com/outpace-stream/outpace-engine/blob/v1.8.0/docs/srt-ingest.md).

## Cast

`OUTPACE_ENABLE_CAST=1` enables `/cast/*` DLNA/UPnP renderer routes. Discovery
only runs when requested and is cached for 60 seconds. A loopback-inaccessible
bind or network namespace may limit renderer reachability; the endpoint reports
`loopback_bind` when not reachable.

## Identity camouflage

`OUTPACE_ACESTREAM_IDENTITY=1` presents an official Linux AceStream profile
to peers, trackers, search, catalog and UPnP. Overrides are in the
`OUTPACE_ACESTREAM_IDENTITY_*` variables. Device id and hardware key are
persisted/generated under `OUTPACE_DATA_DIR`; a read-only or missing
`MemTotal` requires setting `OUTPACE_ACESTREAM_IDENTITY_HARDWARE_KEY`.
