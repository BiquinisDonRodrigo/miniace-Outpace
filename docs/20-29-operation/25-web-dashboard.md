# 25 Web dashboard

[Outpace Dashboard](https://github.com/outpace-stream/outpace-dash)
(`outpace-dash`) is a phone-first web interface to watch, monitor and manage
one or more outpace engines from a browser. It is a separate project and a
separate container image, versioned independently of the engine: the engine
stays headless and the dashboard talks to it over the engine's native HTTP
API.

miniace-Outpace does **not** run the dashboard by default. It is shipped as an
optional Compose overlay, [docker-compose.dash.yml](../../docker-compose.dash.yml),
so the default stack keeps its two containers and its armv7 support.

## Requirements and limits

- **Platforms: `linux/amd64` and `linux/arm64` only.** Upstream publishes no
  `linux/arm/v7` image, so the overlay cannot run on armv7 hosts. The rest of
  the stack still supports armv7 without the overlay.
- **No authentication.** In the `0.1.0` release anyone who can open the
  dashboard can control every engine it is configured for: change engine
  settings with `PATCH /properties`, stop streams, run broadcasts, cast, and
  read viewer IP addresses. Keep it on loopback or a trusted network; see
  [Security](#security).
- The dashboard is a `0.x` project: settings and routes can still change
  between releases. Read its release notes before upgrading.
- It needs engine 1.6.0 or newer; this stack ships 1.8.0. TVBus links in the
  dashboard need engine 1.8.0 and `OUTPACE_ENABLE_TVBUS=1` on the engine.

## Enable it

Set up the persistence directory first. The dashboard image runs as uid
`10001`, and the SQLite play history lives in `/data`:

```sh
mkdir -p data/dash
sudo chown 10001:10001 data/dash
```

If you skip the `chown`, the dashboard starts but cannot open the database:
`GET /api/history` answers `503 history_unavailable` and the play history is
not persisted.

Then start the stack with both Compose files:

```sh
docker compose -f docker-compose.yml -f docker-compose.dash.yml up -d
```

Open <http://127.0.0.1:8080>. The dashboard is published on loopback by
default. To open it to a network you trust, set in `.env`:

```dotenv
DASH_HTTP_HOST=0.0.0.0
DASH_HTTP_PORT=8080
```

and recreate the overlay (`docker compose -f docker-compose.yml -f docker-compose.dash.yml up -d`).

### Update and remove it

```sh
# update
docker compose -f docker-compose.yml -f docker-compose.dash.yml pull
docker compose -f docker-compose.yml -f docker-compose.dash.yml up -d

# remove the dashboard, keep the engine running
docker compose -f docker-compose.yml -f docker-compose.dash.yml down
docker compose up -d
```

The dashboard's play history stays in `data/dash/outpace-dash.sqlite3`; delete
`data/dash/` if you want to discard it.

## How it reaches the engine

The dashboard runs in the project's default bridge network, outside Gluetun's
network namespace, and connects to the engine at `http://gluetun:6878`
(`OUTPACE_DASH_ENGINE` in the overlay, or `url` in `dash.toml`).

- The engine already listens on `0.0.0.0:6878` inside Gluetun's namespace and
  Gluetun's `FIREWALL_INPUT_PORTS=6878` already allows that port from outside
  the tunnel, so no Gluetun firewall or namespace change is needed.
- The dashboard stays reachable when the VPN drops and shows the engine as
  unreachable, which is useful while diagnosing.
- The engine's `Host` guard accepts the single-label name `gluetun` by default.
  If you set `OUTPACE_HOST_CHECK=strict`, add `gluetun` to
  `OUTPACE_ALLOWED_HOSTS` or the dashboard will see HTTP 403.
- The browser talks only to the dashboard; the dashboard proxies the engine's
  native API and media routes (`/streams`, `/events`, `/properties`, ...). It
  does **not** proxy the AceStream compatibility routes (`/ace/*`,
  `/server/api`, `/webui/*`): IPTV clients and an external playlist manager
  keep using `http://<HOST>:6878` directly, as described in
  [21 HTTP API](21-http-api.md).

### Why not inside the VPN namespace?

A dashboard inside Gluetun's network namespace would reach the engine at
`http://127.0.0.1:6878`, but it would need the port published on the `gluetun`
service and added to `FIREWALL_INPUT_PORTS`, and it would go down with the VPN.
Keeping it on the bridge network avoids both.

## Engine flags that unlock dashboard features

Several dashboard pages depend on engine features that this stack leaves off
by default. Enable them in `.env` and recreate `acestream` if you want them:

| Dashboard feature | Engine setting |
|---|---|
| Search page (AceStream search service) | `OUTPACE_COMPAT_ACESTREAM_SERVICES=1` |
| Cast devices (DLNA/UPnP renderers) | `OUTPACE_ENABLE_CAST=1` |
| Prometheus metrics on the Engine page | `OUTPACE_METRICS=1` |
| TVBus links in Play and Cast | `OUTPACE_ENABLE_TVBUS=1` |
| Direct video (browser loads media from the engine) | `OUTPACE_MEDIA_CORS_ORIGINS=<dashboard origin>` |

Sections for a feature the engine reports as off show a notice instead of
data, and engines are never required to have these routes.

**Casting caveat:** the engine builds the URL it hands to the renderer from
its own `OUTPACE_BIND` address, picking a local address of the interface it
binds on. In this stack the engine runs in Gluetun's network namespace, so that
address is a VPN-side/container address that renderers on your LAN cannot
reach, and SSDP discovery from inside the tunnel may not see LAN renderers
either. Expect casting to fail unless the renderer can reach that address;
verify it from the renderer before relying on the feature.

### Direct video

By default every byte of video goes through the dashboard proxy. For an engine
far from the dashboard host, `direct_video = true` on an engine in `dash.toml`
makes the browser load HLS straight from the engine's `public_url`. That
requires the exact dashboard origin (scheme, host and port, no path) in the
engine's `OUTPACE_MEDIA_CORS_ORIGINS`:

```dotenv
OUTPACE_MEDIA_CORS_ORIGINS=https://dash.example.com
```

The viewer's browser must reach the engine's `public_url`. In this stack that
means publishing the engine port through Gluetun (it already is, on
`ACESTREAM_HTTP_PORT`) and a public name in `OUTPACE_ALLOWED_HOSTS`.

## Several engines or a public URL

On its own the overlay configures one engine through `OUTPACE_DASH_ENGINE`
and has no `public_url`, so Copy URL and Open in VLC are disabled. For a
`public_url` or more than one engine, use the config file:

```sh
cp config/dash.toml.example config/dash.toml
# edit config/dash.toml (the example already points at http://gluetun:6878)
```

Uncomment the `./config:/config:ro` volume in `docker-compose.dash.yml` and
recreate the overlay. Mount the directory, never the file: editors save by
replacing the file and a single-file bind mount would keep showing the old one,
so hot reload would never see the change. The file must be readable by uid
`10001` (for example mode `644`).

`dash.toml` is gitignored and reloaded within a few seconds of a change. An
invalid file keeps the last good configuration and reports the error in
`GET /api/engines` and in the logs. See
[dash.example.toml](https://github.com/outpace-stream/outpace-dash/blob/v0.1.0/dash.example.toml)
for all fields.

## Host guard on the dashboard

The dashboard has its own DNS-rebinding guard, equivalent to the engine's. It
answers IP literals, `localhost`, single-label names and `.local`, `.internal`,
`.home.arpa`, `.lan`, `.localdomain` names. If you reach it through a DNS name
(for example behind a reverse proxy), add that name to
`OUTPACE_DASH_ALLOWED_HOSTS`, and make the reverse proxy pass the browser's
`Host` header through, or its same-origin check fails every `POST`, `PUT`,
`DELETE` and `PATCH`. On networks you do not trust, set
`OUTPACE_DASH_HOST_CHECK=strict` and list your names explicitly.

## Security

There is no authentication yet. Anyone who can reach the dashboard can:

- change engine settings through the proxied `PATCH /properties` and persist
  them with `POST /properties/save`;
- stop streams (`DELETE /streams/<network>/<id>`), start warm-ups, run or
  delete broadcasts, start or stop support sources;
- cast to renderers on the engine's network;
- read viewer and peer IP addresses, and the engine's configuration;
- clear the dashboard's play history.

What a visitor cannot do is add engines or change where the dashboard
connects: engines come only from the config file or `OUTPACE_DASH_ENGINE`.

Protect the dashboard like the engine API: keep it on loopback
(`DASH_HTTP_HOST=127.0.0.1`, the default), restrict it with a host firewall,
or put an authenticating reverse proxy in front of it. Exposing it on a LAN or
the internet without one of those exposes every engine it is configured for.

## Data and state

The dashboard uses the repository data directory for its SQLite persistence
(uid `10001`):

```text
data/
└── dash/
    └── outpace-dash.sqlite3    # play history, last 1000 entries per engine
```

Topology and connection details are in
[33 Data layout](../30-39-architecture/33-data-layout.md).
