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
| Active streams | `http://<HOST>:6878/streams` |
| Stream status | `http://<HOST>:6878/streams/ace/<id>/status` |
| Version compatibility route | `http://<HOST>:6878/server/api?method=get_version` |

The `/ace/` and `/server/` routes are provided by the Ace compatibility
subset, controlled by `OUTPACE_ACE_COMPAT` (default on). The native `/streams`
routes remain available. Full native route documentation is upstream:
[native-api.md](https://github.com/outpace-stream/outpace-engine/blob/v1.5.1/docs/native-api.md).

## Host header guard

outpace 1.5+ validates the HTTP `Host` header to prevent DNS rebinding. IP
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
- `/streams` and per-stream status can reveal viewer IP addresses
  (`client_list`).
- Restrict port 6878 with a host firewall or reverse proxy if it should not be
  reachable LAN-wide.
- Gluetun's `FIREWALL_INPUT_PORTS=6878` allows LAN clients to reach the
  published port; container port remapping in `.env` does not change that
  value.
