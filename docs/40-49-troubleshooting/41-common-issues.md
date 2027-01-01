# 41 Common issues

## Engine waits for a forwarded port (`on` mode)

**Symptom:** `engine: no Gluetun forwarded port available yet; waiting` in
`docker compose logs acestream`, and the engine never starts.

**Cause:** `VPN_PORT_FORWARDING=on` is set in `gluetun.env` but Gluetun has not
obtained a port. Typical reasons: the provider or plan does not include native
port forwarding, provider-specific port-forwarding options are missing (for
ProtonVPN, `VPN_PORT_FORWARDING_PROVIDER=protonvpn`, optionally
`PORT_FORWARD_ONLY=on`, and NAT-PMP enabled in the WireGuard configuration),
or the selected server does not support it. Some providers (AirVPN, for
example) do not use Gluetun's native port forwarding; use `static` mode for
their fixed port instead of `on`.

**Fix:** check the
[Gluetun port-forwarding wiki](https://github.com/qdm12/gluetun-wiki/blob/main/setup/options/port-forwarding.md)
and the ProtonVPN recipe in
[14 Gluetun configuration](../10-19-getting-started/14-gluetun-configuration.md),
inspect Gluetun's logs, or switch to the appropriate mode:

```dotenv
# Native automatic port forwarding:
VPN_PORT_FORWARDING=on
# ...or a fixed provider-assigned port:
# VPN_PORT_FORWARDING=static
# VPN_PORT_FORWARDING_STATIC_PORT=<reserved-port>
# ...or no inbound port:
# VPN_PORT_FORWARDING=off
```

Then recreate both services:

```sh
docker compose up -d
```

If your provider does not support port forwarding, leaving it `off` is the
intended configuration; outpace will run outbound-only.

**Check:**

```sh
docker compose logs gluetun | grep -iE "port forward|natpmp|error"
docker compose exec acestream curl -s http://127.0.0.1:8001/v1/portforward
docker compose exec acestream cat /tmp/gluetun/port_forwarding
```

## Engine waits for a static forwarded port (`static` mode)

**Symptom:** `engine: no static forwarded port available yet; waiting` in
`docker compose logs acestream`.

**Cause:** `VPN_PORT_FORWARDING=static` is set but the wrapper did not publish
a valid `/tmp/gluetun/static_port`, or Gluetun itself failed to start because
`VPN_PORT_FORWARDING_STATIC_PORT` is missing/invalid (`gluetun wrapper: ERROR:
VPN_PORT_FORWARDING_STATIC_PORT must be a decimal port 1-65535`).

**Fix:** set `VPN_PORT_FORWARDING_STATIC_PORT` in `gluetun.env` to the port
reserved with your provider (for AirVPN, the port from
<https://airvpn.org/ports/>) and recreate both services:

```sh
docker compose up -d
```

**Check:**

```sh
docker compose logs gluetun | grep -i "gluetun wrapper"
docker compose exec acestream cat /tmp/gluetun/port_forwarding   # static
docker compose exec acestream cat /tmp/gluetun/static_port       # <port>
docker compose logs acestream | grep -iE "static forwarded port|inbound|waiting"
docker compose logs gluetun | grep -iE "firewall|allowed input port"
```

The wrapper adds the static port to `FIREWALL_VPN_INPUT_PORTS` automatically,
so Gluetun's firewall should log the port allowed through `tun0`. If the engine
binds the port locally (`ss -lntup`) but external probes fail, verify that the
port is actually forwarded to your VPN account on the provider's side and that
you use the VPN exit IP, not the Docker host IP. See
[32 P2P port forwarding](../30-39-architecture/32-p2p-port-forwarding.md#verify).

## Engine waits for the Gluetun VPN

**Symptom:** `engine: waiting for the Gluetun VPN to be ready` (`off` or
`static` mode) or `engine: Gluetun control server ... is not reachable yet;
waiting`.

**Cause:** Gluetun is still connecting, failed to authenticate, or the control
API is not answering. The supervisor only starts outpace after the VPN reports
`running` in `off` and `static` modes (in `on` mode it waits for the announced
port).

**Check:**

```sh
docker compose logs gluetun
docker compose exec gluetun ls -la /tmp/gluetun
docker compose exec acestream curl -s http://127.0.0.1:8001/v1/vpn/status
```

Fix the provider settings in `gluetun.env` (credentials, server filters,
protocol). `docker compose up -d` after changes.

## VPN_PORT_FORWARDING changed but the engine did not switch mode

**Symptom:** `engine: WARNING: Gluetun port-forwarding mode changed (...)`
after editing `gluetun.env` and restarting only Gluetun.

**Cause:** the engine reads the mode when it starts. Restarting only Gluetun
does not recreate the engine supervisor state.

**Fix:** recreate both services:

```sh
docker compose up -d
```

A temporary port loss while port forwarding stays `on` (or the static port
file disappears in `static` mode) is different: the engine stops and waits for
the port to return instead of switching to no-port mode.

## NAT-PMP renewal errors (`connection refused` / `i/o timeout`)

**Symptom:** recurring lines in `docker compose logs gluetun` pointing at the
VPN gateway's NAT-PMP responder:

```text
ERROR [port forwarding] adding port mapping: ... read udp
10.2.0.2:x->10.2.0.1:5351: recvfrom: connection refused
INFO  [firewall] removing allowed port <N>...
INFO  [port forwarding] port forwarded is <N>   # seconds later
```

**Cause:** Gluetun refreshes the NAT-PMP mapping every 45 s for a 60 s lease
for providers using NAT-PMP, and some gateways occasionally drop or refuse
one renewal datagram. Builds without the refused-retry fix escalated a single
refused datagram to a full teardown until the next successful negotiation.
The `+pmp` hint in the error text is OpenVPN-specific and does not apply to
WireGuard.

**Fix:** run the Gluetun build with the refused-retry logic
([gluetun #3464](https://github.com/passteque/gluetun/pull/3464), fixing
[#3462](https://github.com/passteque/gluetun/issues/3462)); the digest
pinned in `docker-compose.yml` includes it. Refused renewals are retried
internally, so the announced port stays stable. Persistent `i/o timeout`
outages recover on their own.

**Check:**

```sh
docker compose logs gluetun | grep -iE "port forwarded|refused|timeout"
docker compose exec acestream curl -s http://127.0.0.1:8001/v1/portforward
```

## Engine API answers 403 Forbidden

**Symptom:** `/streams` or a stream URL through the engine answers `403`
with a message like `Host not allowed; add it to OUTPACE_ALLOWED_HOSTS`.

**Cause:** outpace 1.5.0 introduced a DNS-rebinding guard on the `Host`
header. Access by IP address, `localhost`, a Docker service name or a
`.local`/`.lan`/`.internal` name needs no change. A public DNS name,
including a Tailscale MagicDNS name (`*.ts.net`) or a reverse proxy that
forwards the client's `Host`, is refused unless it is listed.

**Fix:** add the name to `OUTPACE_ALLOWED_HOSTS` in `.env` and recreate the
container:

```dotenv
OUTPACE_ALLOWED_HOSTS=media.example.com,*.ts.net
```

```sh
docker compose up -d acestream
```

`OUTPACE_HOST_CHECK=strict` drops the implicit single-label and `.local`
rules; keep IPs, `localhost` and the desired names in
`OUTPACE_ALLOWED_HOSTS` in that mode.

## Stream does not play or the content id cannot be resolved

**Symptom:** playback fails or stalls, and the acestream log shows a catalog or
descriptor resolution failure.

**Cause:** outpace is an independent reimplementation of the public
AceStream live path. It resolves content ids through the signed catalog and
targets public, unencrypted live streams; premium/account streams and some
legacy or unusual transports are out of scope. A catalog outage or a stale
content id also fails closed.

**Check:**

```sh
docker compose exec acestream /opt/miniace-outpace/healthcheck.sh
docker compose exec acestream curl -s \
  'http://127.0.0.1:6878/server/api?method=get_version'
docker compose logs acestream | grep -iE 'catalog|descriptor|resolution|error'
```

Test the id directly on the native route:

```sh
curl -v 'http://127.0.0.1:6878/streams/ace/cid:<content-id>.ts' -o /dev/null
```

The `/ace/getstream` route is the compatibility route. If the native route
works but the compatibility URL does not, check `OUTPACE_ACE_COMPAT` (default
on) and the selector format (`id=` / `infohash=`).

## TVBus channel does not start

**Symptom:** a `tvbus://<id>` request fails, returns `404` or reports
`no_peers`.

**Cause:** TVBus is experimental and off by default. Without
`OUTPACE_ENABLE_TVBUS=1` the `/streams/tvbus/...` routes do not exist. With it
on, `no_peers` means the channel is offline or none of its peers accepted a
connection within 30 seconds; the channel may also need UDP that the tunnel
or network blocks.

**Fix:** set `OUTPACE_ENABLE_TVBUS=1` in `.env` and recreate the container
(`docker compose up -d`). Check the engine summary and try the channel on the
native route:

```sh
docker compose exec acestream curl -s http://127.0.0.1:6878/networks
curl -v 'http://127.0.0.1:6878/streams/tvbus/<id>.ts' -o /dev/null
```

Inbound TVBus TCP stays blocked by the Gluetun VPN firewall because only the
forwarded port is opened; outbound UDP still works through the tunnel. See
[24 Advanced configuration](../20-29-operation/24-advanced-configuration.md#tvbus-experimental).

## Stream ends 30 to 60 seconds after the last viewer

**Symptom:** a stream played with no client attached disappears on its own a
minute or so after it was started or after the last viewer left.

**Cause:** since outpace 1.7.0 the 30-second idle grace period starts when the
last viewer, HLS client or lease leaves, so a stream usually ends 30 to 60
seconds after that instead of immediately. That is intended behaviour.

**Fix:** keep a viewer attached or use `DELETE /streams/ace/<id>` to stop it at
once. The `POST /streams/ace/<id>` warm-up start is still kept about a minute.

## Audio normalization fails at startup

**Cause:** `OUTPACE_HLS_AUDIO_NORMALIZE` or `OUTPACE_LIVE_AUDIO_NORMALIZE` is
enabled but FFmpeg is not available in the stock `miniace-Outpace` image.

**Fix:** set both switches to `false`/`0`, or build a custom image including
FFmpeg with the required codecs and set `OUTPACE_FFMPEG_PATH`. See the
upstream [live audio guide](https://github.com/outpace-stream/outpace-engine/blob/v1.8.0/docs/live-audio.md).

## SRT startup failure

**Cause:** `OUTPACE_SRT_BIND` is set on the official outpace release binary,
which is built without the optional `srt` feature.

**Fix:** leave `OUTPACE_SRT_*` unset, or build outpace with `--features srt`
and use a custom image. The passphrase file must be a regular file owned by
the daemon UID with no group/other permissions.

## Startup fails while reading `outpace.toml`

**Symptom:** the acestream container exits or logs an outpace error naming a
TOML key and line, or `cannot read config file ...`, and `/healthz` never
becomes healthy.

**Cause:** outpace 1.8.0 reads the TOML file named by `OUTPACE_CONFIG`; when
that is unset or empty, the stack default is
`/acestream/outpace/outpace.toml`. A missing file is fine, but an unreadable,
invalid TOML file, unknown key, wrongly typed value or config over
`4 MiB` stops startup.

**Check:** validate with the same path and environment outpace uses:

```sh
docker compose logs acestream | tail -n 80
docker compose exec acestream sh -c \
  'outpace config check --config "${OUTPACE_CONFIG:-$OUTPACE_DATA_DIR/outpace.toml}"'
```

When checking a port-forwarding mode, include the supervisor overrides
(`OUTPACE_ENABLE_INBOUND`, `OUTPACE_PEER_LISTEN`, `OUTPACE_ENABLE_PORT_MAPPING`)
if your configuration depends on them. Fix the reported line/key in
`data/acestream/outpace/outpace.toml` or set `OUTPACE_CONFIG` to a readable
file; removing the file restores defaults, and recreating the container
restarts the engine.

## A TOML or saved setting seems ignored

**Cause:** startup layers have a strict precedence: built-in defaults,
`OUTPACE_DEFAULTS_FILE`, the TOML config file, `OUTPACE_*` environment
variables from `.env` and `--set`. An explicit variable in `.env` hides the
same property in `outpace.toml`; a saved runtime value written to the file
still loses to the environment on the next start.

**Check:** ask outpace which layer supplied each value:

```sh
docker compose exec acestream sh -c \
  'outpace config show --config "${OUTPACE_CONFIG:-$OUTPACE_DATA_DIR/outpace.toml}"'
```

**Fix:** remove or adjust the conflicting variable in `.env` and recreate the
container, or edit the TOML file and restart it, according to the source layer
shown by `config show`.

## Runtime settings changes disappear after restart

**Cause:** `PATCH /properties` changes live process state only. Outpace 1.8.0
discards HTTP changes when the process restarts unless they are saved with
`POST /properties/save`, which writes the engine config file.

**Fix:** save with `POST /properties/save` before restarting, or put the
setting in `.env`/`outpace.toml`. Remember that explicit `.env` variables still
override saved TOML values. The API is unauthenticated, so also restrict who
can reach the published port.

## Startup rejects `OUTPACE_SESSION_BUFFER`

**Cause:** outpace 1.8.0 rejects values above `1048576` (and values below `1`)
instead of clamping them.

**Fix:** set `OUTPACE_SESSION_BUFFER` in `.env`/`outpace.toml` to an integer
within `1..1048576` or unset it to use the default `256`, then recreate the
container.

## Direct `/ace/getstream` returns 503

**Cause:** `OUTPACE_ACE_TS_STARTUP_TIMEOUT_MS` is enabled and no media arrived
within the configured first-media deadline, or the upstream ended before
output. The response is retryable (`503` with `Retry-After: 1`).

**Fix:** verify the stream and network are healthy, retry playback, or leave
`OUTPACE_ACE_TS_STARTUP_TIMEOUT_MS=0` (the default) to disable the deadline.

## Private tracker or Tailscale peers are ignored

**Cause:** outpace 1.8.0 ignores non-global private/CGNAT/reserved addresses
returned by trackers and peers unless the operator explicitly opts in. A
private tracker or shared address such as Tailscale `100.64.x.x` needs the
opt-in, as did private tracker addresses in earlier releases.

**Fix:** only for controlled/trusted networks, set:

```dotenv
OUTPACE_TRACKER_ALLOW_NON_GLOBAL=1
```

Then recreate the container. Do not enable it on a public deployment.

## Engine refuses to start with TVBus and private peer mode

**Symptom:** startup fails with a configuration error after enabling both
`OUTPACE_PRIVATE_PEERS` and `OUTPACE_ENABLE_TVBUS=1`.

**Cause:** private peer mode refuses to start with TVBus enabled. TVBus is a
public network with broker requests and random UDP/TCP ports, which cannot be
reconciled with an outbound-only allowlist.

**Fix:** disable one of them in `.env` and recreate the container.

## Anyone on the network can change engine settings

**Symptom/Cause:** outpace 1.6.0 and later expose `PATCH /properties` and
`POST /properties/save`. The HTTP API has no authentication, and this stack
publishes port 6878 through Gluetun; anyone who can reach it can change
settings, including listeners, the Host check or the configured FFmpeg path.

**Fix:** restrict port 6878 with a host firewall or put an authenticating
reverse proxy in front of it, unless every device that can reach the port is
trusted. Check the effective configuration with `GET /properties` or
`outpace config show`.

## Old `ACESTREAM_*` tuning has no effect

**Symptom:** changing `ACESTREAM_MAX_CONNECTIONS`, `ACESTREAM_CACHE_LIMIT_GB`,
`ACESTREAM_UPLOAD_LIMIT`, slot-manager variables or `ACESTREAM_EXTRA_FLAGS`
does nothing.

**Cause:** miniace-Outpace runs outpace on every architecture. Those variables
configured the official engine and are no longer read. The current knobs are
`OUTPACE_*`; see
[13 Outpace configuration](../10-19-getting-started/13-outpace-configuration.md).

## Legacy playlist/IPFS endpoints return nothing

**Symptom:** port 8080 is closed, `data/playlists/` is empty, and no
`data/sources.json` is read; IPNS fetches fail.

**Cause:** Kubo, IPFS/IPNS, `sync.py` and the playlist HTTP server were
removed intentionally. Playlist management moved to an external project.

**Fix:** point the external manager at the engine HTTP API; see
[21 HTTP API](../20-29-operation/21-http-api.md) and
[43 Migration](43-migration.md). Remove legacy `data/ipfs/`,
`data/playlists/` and `data/sources.json` once migrated.

## 16 KiB-page ARM kernels

outpace does not embed the Android libraries that break some third-party ARM
AceStream images on 16 KiB-page kernels, but upstream has not formally
qualified that configuration. If the engine starts but playback fails on a
16 KiB-page kernel, test the same stream on a 4 KiB-page host before filing
a bug.

## Streams fail from clients but work on the server

**Cause:** the client must reach the engine port (`ACESTREAM_HTTP_PORT`,
default 6878) on the same host, and Gluetun's firewall must allow it
(`FIREWALL_INPUT_PORTS=6878`, set by Compose). A public DNS name may also be
blocked by the Host guard.

**Check:** open the stream URL from the client; verify the host is reachable
and allowed. See [22 Clients](../20-29-operation/22-clients.md).

## Container unhealthy

The healthcheck probes outpace's `/healthz` through the engine's own
healthcheck command. The container is unhealthy while the supervisor is
waiting for the VPN or for a forwarded port; that is expected in
port-forwarding mode before Gluetun announces a port. Check:

```sh
docker compose ps
docker compose logs acestream
docker compose exec acestream /opt/miniace-outpace/healthcheck.sh
```

## `docker compose pull` denied

The GHCR package is public, so a denial usually means you are logged in to
ghcr.io with an expired or insufficient token: run `docker logout ghcr.io`
and retry, or build locally (`docker compose up -d --build`) to avoid the
registry entirely.

## Port already in use

Change `ACESTREAM_HTTP_PORT` in `.env` and run `docker compose up -d`. The
container port stays 6878 (or the port in `OUTPACE_BIND`), so nothing else
needs editing. If you changed `OUTPACE_BIND` itself, update the Compose port
mapping and healthcheck accordingly.

## `gluetun.env` or `.env` rejected as invalid

Docker Compose requires both files to exist when starting the stack. Copy
both templates:

```sh
cp .env.example .env
cp gluetun.env.example gluetun.env
```

Then configure `gluetun.env` following the
[Gluetun provider wiki](https://github.com/qdm12/gluetun-wiki/tree/main/setup/providers).
