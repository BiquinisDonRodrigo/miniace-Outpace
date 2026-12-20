# 22 Clients

## URLs

| Purpose | URL |
|---|---|
| AceStream-compatible stream | `http://<HOST>:6878/ace/getstream?id=<infohash>` |
| Native MPEG-TS stream | `http://<HOST>:6878/streams/ace/cid:<content-id>` |
| Native HLS stream | `http://<HOST>:6878/streams/ace/cid:<content-id>.m3u8` |
| Health | `http://<HOST>:6878/healthz` |

`<HOST>` is the address of the Docker host as seen by the client: its LAN
IP (`192.168.x.x`), a Tailscale address (`100.64.x.x`) or a DNS name. If the
client uses a public DNS name or Tailscale MagicDNS name, add it to
`OUTPACE_ALLOWED_HOSTS` (see [21 HTTP API](21-http-api.md#host-header-guard)).

If you changed `ACESTREAM_HTTP_PORT` in `.env`, replace `6878` with your host
port.

**Playlists** are handled by an external project. It only needs to generate
an M3U file whose entries point at the stream URLs above; this repository no
longer downloads sources or serves playlists. The legacy playlist port 8080
is no longer published and is free for that external manager.

## TiviMate

1. Generate an M3U playlist externally pointing at
   `http://<HOST>:6878/ace/getstream?id=<hash>` (one entry per stream).
2. Add it as an M3U playlist from its URL or local file.

## VLC

Open network stream → `http://<HOST>:6878/ace/getstream?id=<hash>`, or paste
an individual native URL such as
`http://<HOST>:6878/streams/ace/cid:<content-id>.m3u8`.

## Jellyfin

Add an M3U tuner pointing at a playlist generated externally. Streams are
proxied through the engine, so no AceStream plugin is required on the client
side.

## Firewall

Gluetun's `FIREWALL_INPUT_PORTS=6878` allows LAN clients to reach the
published port. Those are container ports, which do not change when you
remap host ports in `.env`, so this line rarely needs editing. If a client
cannot connect while the server can, see
[41 Common issues](../40-49-troubleshooting/41-common-issues.md).
