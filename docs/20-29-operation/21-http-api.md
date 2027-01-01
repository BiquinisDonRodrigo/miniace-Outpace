# 21 HTTP API

miniace-Outpace exposes only the outpace engine HTTP API, published through
Gluetun on `ACESTREAM_HTTP_PORT` (host default `6878`; container port is the
last component of `OUTPACE_BIND`, default `6878`).

Playlist fetching, IPFS/IPNS resolution, M3U rewriting and playlist serving
are intentionally **not** part of this repository. An external playlist
manager can generate playlists that point at the URLs below and update on its
own schedule.

## Endpoints

| Purpose | URL |
|---|---|
| Health | `http://<HOST>:6878/healthz` |
| AceStream-compatible stream | `http://<HOST>:6878/ace/getstream?id=<content-id>` |
| AceStream-compatible stream (infohash) | `http://<HOST>:6878/ace/getstream?infohash=<infohash>` |
| Native MPEG-TS | `http://<HOST>:6878/streams/ace/cid:<content-id>` |
| Native HLS | `http://<HOST>:6878/streams/ace/cid:<content-id>.m3u8` |
| Native TVBus MPEG-TS | `http://<HOST>:6878/streams/tvbus/<id>.ts` (needs `OUTPACE_ENABLE_TVBUS=1`) |
| Native TVBus HLS | `http://<HOST>:6878/streams/tvbus/<id>.m3u8` (needs `OUTPACE_ENABLE_TVBUS=1`) |
| Active streams | `http://<HOST>:6878/streams` |
| Stream status | `http://<HOST>:6878/streams/ace/<id>/status` |
| Start a stream without a viewer | `POST http://<HOST>:6878/streams/ace/<id>` |
| Stream peers / piece window / event log | `http://<HOST>:6878/streams/ace/<id>/peers`, `/pieces`, `/log` |
| Engine summary | `http://<HOST>:6878/engine` |
| Event feed | `http://<HOST>:6878/events` |
| Broadcasts | `http://<HOST>:6878/broadcasts` |
| Broadcast peers | `http://<HOST>:6878/broadcast/<name>/peers` |
| Support streams | `http://<HOST>:6878/support` |
| Read runtime properties | `http://<HOST>:6878/properties` (`GET`) |
| Change runtime properties | `http://<HOST>:6878/properties` (`PATCH`) |
| Persist properties to `outpace.toml` | `http://<HOST>:6878/properties/save` (`POST`) |
| Reload reloadable settings | `http://<HOST>:6878/engine/reload` (`POST`, or `SIGHUP`) |
| Version compatibility route | `http://<HOST>:6878/server/api?method=get_version` |

The `/ace/` and `/server/` routes are provided by the Ace compatibility
subset, controlled by `OUTPACE_ACE_COMPAT` (default on). The native `/streams`
routes remain available.

Routes added in outpace 1.6.0:

- `GET /engine`, `/events`, `/broadcasts`, `/streams/ace/<id>/peers`,
  `/pieces`, `/log` and `GET /support` are read-only and never start a stream.
- `POST /streams/ace/<id>` starts a stream without a viewer and keeps it for
  60 seconds (for example to warm it up before casting).
- `GET /properties` reads effective settings, `PATCH /properties` changes
  them, `POST /properties/save` writes them to the engine config file and
  `POST /engine/reload` applies reloadable settings such as listeners, port
  mapping and declared pull/support sources. The property API reports which
  changes apply now, to new sessions/requests, on reload or after restart.

Changes in outpace 1.7.0 and 1.8.0:

- **No routes were added or removed** between 1.6.0 and 1.8.0, and no reply
  field or setting default was removed or changed. Only the TVBus stream
  endpoints above are new, and only when `OUTPACE_ENABLE_TVBUS=1`.
- 1.7.0 adds a `cushion` object to the stream status and the event feed with
  the startup buffer, the ready pieces and the HLS playlist duration.
  `lag.head_ms` now stays available for up to 30 seconds when the ready queue
  is empty instead of turning `null` at once.
- 1.7.0 adds `delivery_ms` (average time a peer takes to deliver a piece) and
  `unanswered_timeouts` (consecutive unanswered requests) to the per-peer
  reply at `GET /streams/ace/<id>/peers` and to the event feed.
- 1.8.0 adds `recovery.skipped_behind_live` to the stream status and the
  `outpace_session_skipped_behind_live` Prometheus metric, counting jumps made
  after playback fell too far behind the live edge.
- 1.7.0 changes behavior, not shape: a stream with no viewers, HLS clients or
  leases left is torn down 30 to 60 seconds after the last one leaves (it used
  to be 0 to 30).

Full native route documentation is upstream:
[native-api.md](https://github.com/outpace-stream/outpace-engine/blob/v1.8.0/docs/native-api.md),
[event feed](https://github.com/outpace-stream/outpace-engine/wiki/Event-Feed),
[properties](https://github.com/outpace-stream/outpace-engine/wiki/Properties)
and [TVBus](https://github.com/outpace-stream/outpace-engine/blob/v1.8.0/docs/wiki/TVBus.md).

## CORS and the Host guard

`OUTPACE_MEDIA_CORS_ORIGINS` allows up to 16 exact browser origins to read
native media routes cross-origin. It applies only to `GET`/`HEAD` (and matching
`OPTIONS` preflight) of `/streams/<network>/<file>`, `/streams/<network>/<id>/seg/...`,
`/vod/...` and `/origin-hls/<token>/...`; never to JSON, state-changing,
`/origin-hls/<token>/cmd` or compatibility routes. The Host guard below is
separate.

## Host header guard

outpace 1.5 and later validate the HTTP `Host` header to prevent DNS rebinding. IP
addresses, `localhost`, `*.localhost`, Docker single-label names and
`.local`/`.lan`/`.internal`/`.home.arpa`/`.localdomain` names pass by default.
A public DNS name, Tailscale MagicDNS name (`*.ts.net`) or reverse-proxy host
must be listed in `OUTPACE_ALLOWED_HOSTS`:

```dotenv
OUTPACE_ALLOWED_HOSTS=media.example.com,*.ts.net
OUTPACE_HOST_CHECK=strict
```

`OUTPACE_HOST_CHECK=strict` also stops trusting implicit local names.

## Security

- The API has no authentication.
- **Anyone who can reach the API can read and change engine settings in
  outpace 1.8.0 and save them for the next start** (`PATCH /properties`,
  `POST /properties/save`). This can open listeners, disable the Host check,
  choose the data directory or configure a local FFmpeg path. Keep the port
  behind a host firewall or an authenticating reverse proxy unless every
  device that can reach it is trusted.
- `/streams` and per-stream status can reveal viewer IP addresses
  (`client_list`).
- Restrict port 6878 with a host firewall or reverse proxy if it should not be
  reachable LAN-wide.
- Gluetun's `FIREWALL_INPUT_PORTS=6878` allows LAN clients to reach the
  published port; container port remapping in `.env` does not change that
  value.
- Web pages on other origins are refused for cross-site state-changing
  support start/stop requests; this is separate from the CORS setting and from
  the unauthenticated direct API access above.
