# 24 Advanced configuration

Most outpace features are configured directly through `OUTPACE_*` variables in
`.env`; the full reference is
[13 Outpace configuration](../10-19-getting-started/13-outpace-configuration.md)
and [.env.example](../../.env.example). This page highlights the features with
extra operational caveats.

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
[upstream guide](https://github.com/outpace-stream/outpace-engine/blob/v1.5.1/docs/private-peer-mode.md).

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
[timeshift guide](https://github.com/outpace-stream/outpace-engine/blob/v1.5.1/docs/timeshift.md).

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
[live audio guide](https://github.com/outpace-stream/outpace-engine/blob/v1.5.1/docs/live-audio.md).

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
[SRT guide](https://github.com/outpace-stream/outpace-engine/blob/v1.5.1/docs/srt-ingest.md).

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
