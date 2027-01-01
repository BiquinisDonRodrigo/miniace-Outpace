# miniace-Outpace

[![Build image](https://github.com/BiquinisDonRodrigo/miniace-Outpace/actions/workflows/docker.yml/badge.svg)](https://github.com/BiquinisDonRodrigo/miniace-Outpace/actions/workflows/docker.yml)

Dockerized [AceStream](https://www.acestream.org/) P2P engine behind a
Gluetun-managed VPN tunnel. The engine is
[outpace](https://github.com/outpace-stream/outpace-engine) by
[@jamezrin](https://github.com/jamezrin), an open-source Rust implementation
of the public AceStream live path. The image is multi-arch:
`linux/amd64`, `linux/arm64` and `linux/arm/v7`.

The default stack has two containers and one custom image:

| Service | Image | Role |
|---|---|---|
| gluetun | `qmcgaw/gluetun` (official, digest-pinned) | VPN tunnel, firewall, optional provider port forwarding, published port |
| acestream | `ghcr.io/biquinisdonrodrigo/miniace-outpace:latest` (built by CI) | outpace engine + Gluetun/VPN port supervisor |

An optional Compose overlay adds a third service, the
[Outpace Dashboard](docs/20-29-operation/25-web-dashboard.md) web interface
(`outpace-dash`, amd64/arm64 only, no authentication). It is never started by
default.

Playlist management, IPFS/IPNS resolution and M3U generation are deliberately
outside this project: an external playlist manager can call the engine's HTTP
API and update independently.

```text
IPTV client / external playlist manager
   │  stream: http://<HOST>:6878/ace/getstream?id=<hash>
   │  native: http://<HOST>:6878/streams/ace/cid:<content-id>
   ▼
[gluetun] ──netns──► [acestream: outpace]
                         │  outpace P2P through the VPN
                         ▼
                    VPN provider (outbound always;
                    inbound port when port forwarding is enabled)
```

## Table of contents

- [Features](#features)
- [Requirements](#requirements)
- [Quick start](#quick-start)
- [Configuration](#configuration)
- [Gluetun and VPN providers](#gluetun-and-vpn-providers)
- [Port forwarding modes](#port-forwarding-modes)
- [Connecting clients](#connecting-clients)
- [Data layout](#data-layout)
- [Updates](#updates)
- [Build & CI](#build--ci)
- [Troubleshooting](#troubleshooting)
- [Security notes](#security-notes)
- [Documentation](#documentation)
- [Legal](#legal)
- [License](#license)
- [Acknowledgements](#acknowledgements)

## Features

- Any VPN provider supported by Gluetun is configured through a separate
  `gluetun.env`; credentials never reach the engine container.
- Works with every provider port-forwarding model:
  - Gluetun-native port forwarding (`VPN_PORT_FORWARDING=on`) → outpace binds
    the port announced by Gluetun and rebinds automatically when it rotates;
  - fixed/manually assigned port (`VPN_PORT_FORWARDING=static`, for example
    AirVPN) → the wrapper allows the port on the tunnel firewall and outpace
    binds it after the VPN is running;
  - no port forwarding (`VPN_PORT_FORWARDING=off`) → outpace runs
    outbound-only with inbound serving disabled and does not wait for a port.
- Every operational outpace 1.8.0 environment setting is exposed in
  [.env.example](.env.example), grouped and documented.
- Optional per-engine TOML settings at `data/acestream/outpace/outpace.toml`
  (or `OUTPACE_CONFIG`), with `OUTPACE_*` variables taking precedence.
- Runtime inspection and settings routes from outpace 1.8.0 (`/engine`,
  `/properties`, `/events`, per-stream peers/pieces/log and broadcasts).
  These routes are unauthenticated: see [Security notes](#security-notes).
- Experimental TVBus support behind `OUTPACE_ENABLE_TVBUS=1`: public,
  unencrypted channels at `/streams/tvbus/<id>.ts` and `.m3u8`. Off by
  default, uses random UDP ports that are not forwarded, and is refused with
  private peer mode.
- Optional web dashboard overlay (`docker-compose.dash.yml`): monitors,
  manages and plays streams from a browser. amd64/arm64 only, unauthenticated
  and published on loopback by default; see
  [25 Web dashboard](docs/20-29-operation/25-web-dashboard.md).
- Built-in network diagnostics (`iperf3`, `iftop`, `nload`, `mtr-tiny`,
  `tcpdump`, `dig`, `ping`, `bmon`, `net-tools`, `iproute2`, `jq`).
- No Python runtime, no Kubo, no IPFS/IPNS, no bundled playlist sync or HTTP
  playlist server.
- Native images for x86_64, arm64 and armv7.

## Requirements

- Docker Engine + Docker Compose v2 on x86_64, arm64 or armv7 (armhf). The
  same `latest` tag resolves to the right architecture.
- `/dev/net/tun` on the host (granted to Gluetun via `devices:`) and
  `NET_ADMIN` (granted in `docker-compose.yml`).
- A VPN provider supported by
  [Gluetun](https://github.com/qdm12/gluetun-wiki/tree/main/setup/providers).
  Configure it exactly as the provider wiki page describes. Ready-to-use
  ProtonVPN and AirVPN recipes are in
  [14 Gluetun configuration](docs/10-19-getting-started/14-gluetun-configuration.md).
- Port forwarding is optional. Use `VPN_PORT_FORWARDING=on` for Gluetun-native
  providers, `VPN_PORT_FORWARDING=static` plus `VPN_PORT_FORWARDING_STATIC_PORT`
  for a fixed provider-assigned port, or `off` if your provider does not offer
  it; the engine still works over outbound connections.
- One free TCP host port for the engine HTTP API (default 6878).
- Outbound internet access; LAN or Tailscale clients able to reach the
  published engine port.

## Quick start

```sh
git clone https://github.com/BiquinisDonRodrigo/miniace-Outpace.git
cd miniace-Outpace

cp .env.example .env
cp gluetun.env.example gluetun.env
# edit gluetun.env following your provider's Gluetun wiki page
# edit .env only if you want to tune the engine (defaults work)

docker compose up -d    # pulls the prebuilt image from GHCR
```

Watch the first boot:

```sh
docker compose ps
docker compose logs -f gluetun acestream
```

Gluetun establishes the VPN first. In `on` mode the engine waits for the
announced port; in `static` mode it waits for the VPN and the fixed port; in
`off` mode it starts as soon as the VPN is ready with inbound serving
disabled.

## Configuration

Two files are kept separate and both are gitignored:

| File | Purpose | Template |
|---|---|---|
| `gluetun.env` | VPN provider, credentials, protocol and port-forwarding options | [gluetun.env.example](gluetun.env.example) |
| `.env` | miniace-Outpace and outpace engine settings | [.env.example](.env.example) |

The full reference for engine and stack variables is
[13 Outpace configuration](docs/10-19-getting-started/13-outpace-configuration.md).
The Gluetun guide is
[14 Gluetun configuration](docs/10-19-getting-started/14-gluetun-configuration.md).

Every `OUTPACE_*` variable in [.env.example](.env.example) has its own comment
describing the effect, unit, default and accepted values. The file follows the
upstream outpace 1.8.0 configuration reference; test-only variables are not
included. Optional settings that must stay absent for engine defaults remain
commented out.

Outpace 1.8.0 also reads an optional TOML config file. Unless `OUTPACE_CONFIG`
overrides it, the supervisor resolves `/acestream/outpace/outpace.toml`
(`data/acestream/outpace/outpace.toml` on the host). Startup precedence is:
built-in defaults, optional defaults file, TOML config file, `OUTPACE_*`
environment variables from `.env`, then CLI `--set`. A missing TOML file is
fine; an invalid one stops startup. Runtime changes made through
`PATCH /properties` are lost on restart unless saved with
`POST /properties/save`; explicit environment variables still win at the next
start. Details and validation commands:
[13 Outpace configuration](docs/10-19-getting-started/13-outpace-configuration.md).

## Gluetun and VPN providers

Configure Gluetun only through `gluetun.env`. Starting points:

- [Gluetun provider setup](https://github.com/qdm12/gluetun-wiki/tree/main/setup/providers)
- [Gluetun port-forwarding options](https://github.com/qdm12/gluetun-wiki/blob/main/setup/options/port-forwarding.md)
- [ProtonVPN and AirVPN recipes](docs/10-19-getting-started/14-gluetun-configuration.md)

The Compose service loads `gluetun.env` into the Gluetun container. A tiny
wrapper entrypoint publishes the port-forwarding mode
(`VPN_PORT_FORWARDING=on|off|static`) and, in `static` mode, the fixed port to
the shared volume, then executes the official `/gluetun-entrypoint`. In
`static` mode the wrapper also starts Gluetun with native port forwarding
disabled and adds the fixed port to `FIREWALL_VPN_INPUT_PORTS`. The engine
container mounts that volume read-only; no VPN credential is passed to it.

Do not copy the control server, firewall or network settings into
`gluetun.env`: `docker-compose.yml` owns them (the static port firewall entry
is managed automatically by the wrapper).

## Port forwarding modes

| | `VPN_PORT_FORWARDING=on` | `VPN_PORT_FORWARDING=static` | `VPN_PORT_FORWARDING=off` |
|---|---|---|---|
| Typical providers | ProtonVPN, PIA, PrivateVPN, Perfect Privacy | AirVPN and other fixed-port providers | providers without port forwarding |
| VPN tunnel and kill switch | yes | yes | yes |
| HTTP API | yes | yes | yes |
| Outbound P2P connections | yes | yes | yes |
| Inbound P2P connections | yes, the port announced by Gluetun | yes, the fixed `VPN_PORT_FORWARDING_STATIC_PORT` | no, forced off |
| Outbound reciprocal upload | `OUTPACE_ENABLE_SEEDING` | `OUTPACE_ENABLE_SEEDING` | `OUTPACE_ENABLE_SEEDING` |
| Waits for a port | yes, announced by Gluetun | yes, after VPN running | no |
| Tracks port rotation/change | yes | watches the static port file | no |

In modes `on` and `static`, `OUTPACE_ENABLE_INBOUND` is passed as configured
(default 1) and the supervisor sets `OUTPACE_PEER_LISTEN=0.0.0.0:<port>`. In
`off` mode, the supervisor forces `OUTPACE_ENABLE_INBOUND=0` and
`OUTPACE_ENABLE_PORT_MAPPING=0`, so the engine never exposes an unforwarded
listener. `OUTPACE_ENABLE_PORT_MAPPING` is always 0 in this stack because
Gluetun owns NAT-PMP/UPnP.

A temporary loss of the port stops the engine and waits for a valid port; it
does not switch to no-port mode. Changing `VPN_PORT_FORWARDING` (or the static
port) in `gluetun.env` requires recreating both services
(`docker compose up -d`).

Details: [32 P2P port forwarding](docs/30-39-architecture/32-p2p-port-forwarding.md).

## Connecting clients

The engine HTTP API is published on the host on `ACESTREAM_HTTP_PORT`
(default 6878) through Gluetun's firewall (`FIREWALL_INPUT_PORTS=6878`).

| Purpose | URL |
|---|---|
| AceStream-compatible stream | `http://<HOST>:6878/ace/getstream?id=<hash>` |
| Native MPEG-TS stream | `http://<HOST>:6878/streams/ace/cid:<content-id>` |
| Native HLS stream | `http://<HOST>:6878/streams/ace/cid:<content-id>.m3u8` |
| Health | `http://<HOST>:6878/healthz` |

Playlists are managed by an external project. It can generate M3U files that
point at the stream endpoints above. See
[21 HTTP API](docs/20-29-operation/21-http-api.md) and
[22 Clients](docs/20-29-operation/22-clients.md).

Verify the stack at any time:

```sh
docker compose logs gluetun | grep -i "forwarded port"   # when enabled
docker compose logs acestream | grep "starting outpace"
docker compose exec acestream /opt/miniace-outpace/healthcheck.sh
docker compose exec acestream curl -fsS http://127.0.0.1:6878/healthz
```

## Data layout

```text
data/
├── gluetun/        # forwarded_port, static_port, port_forwarding, ip (runtime)
└── acestream/
    └── outpace/
        ├── outpace.toml    # optional engine TOML settings (operator-managed)
        ├── identity.seed   # outpace node identity
        ├── descriptors/    # optional catalog descriptor fallback
        └── cache/          # optional disk piece cache
```

Everything lives in bind mounts under `data/` and survives container
recreates. Existing `data/ipfs/`, `data/playlists/` and `data/sources.json`
from older versions are no longer read and can be removed once migrated.
Details: [33 Data layout](docs/30-39-architecture/33-data-layout.md).

## Updates

```sh
docker compose pull
docker compose up -d
```

The engine identity, optional `outpace.toml`, descriptor cache and optional
disk cache persist in `data/acestream/`. Runtime `/properties` changes live in
memory unless saved to `outpace.toml`; environment variables in `.env` still
take precedence on the next start. With `VPN_PORT_FORWARDING=on`, Gluetun may rotate the port
on reconnect; the watcher detects it within `PORT_WATCH_INTERVAL_S` and
restarts the engine so it rebinds. In `static` mode the port is fixed and only
changes if you edit `gluetun.env` and recreate the stack. Since outpace 1.7.0 a
stream with no viewers, HLS clients or leases left is torn down 30 to 60
seconds after the last one leaves; it used to be 0 to 30. TVBus is opt-in with
`OUTPACE_ENABLE_TVBUS=1` and needs the `acestream` container recreated.
Maintenance guide:
[23 Maintenance](docs/20-29-operation/23-maintenance.md).

## Build & CI

`.github/workflows/docker.yml` builds `images/outpace` and publishes it to
[GHCR](https://github.com/BiquinisDonRodrigo/miniace-Outpace/pkgs/container/miniace-outpace):

- push to `main` → `latest` + `sha-<short>`
- tag `vX.Y.Z` → `X.Y.Z` and `X.Y`
- pull requests → validate, test and build only (no push)

CI runs `tests/integration/run.sh` (shell syntax, isolated Compose validation
and supervisor tests with a mock Gluetun API), builds the multi-arch manifest
and smoke-tests the amd64 image (`outpace --version`, tools, TOML validation
and precedence). The manifest contains `linux/amd64`, `linux/arm64` and
`linux/arm/v7`.
To build locally instead of pulling:

```sh
docker compose up -d --build
```

Details: [53 CI/CD](docs/50-59-development/53-ci-cd.md).

## Troubleshooting

- **Engine waits for a forwarded port** (`engine: no Gluetun forwarded port
  available yet; waiting`): mode `on` is set but Gluetun has not announced a
  port. Check your provider plan, the provider-specific port-forwarding
  options (for ProtonVPN, NAT-PMP enabled in the WireGuard config,
  `VPN_PORT_FORWARDING_PROVIDER=protonvpn` and optionally
  `PORT_FORWARD_ONLY=on`) and `docker compose logs gluetun`. Providers with a
  fixed manual port use `VPN_PORT_FORWARDING=static` +
  `VPN_PORT_FORWARDING_STATIC_PORT`; providers without port forwarding use
  `VPN_PORT_FORWARDING=off`. Recreate the stack after changing `gluetun.env`.
- **Engine waits for a static port** (`engine: no static forwarded port
  available yet; waiting`): mode `static` is set but
  `VPN_PORT_FORWARDING_STATIC_PORT` is missing/invalid or Gluetun has not
  started. Check `docker compose logs gluetun` for `gluetun wrapper` errors.
- **Engine waits for the Gluetun VPN**: Gluetun has not reported
  `{"status":"running"}` on its control API. Check `docker compose logs gluetun`.
- **Engine API returns 403**: outpace guards the `Host` header. IPs,
  `localhost`, Docker names and `.local`/`.lan` work; a public DNS or Tailscale
  MagicDNS name needs `OUTPACE_ALLOWED_HOSTS`. See
  [41 Common issues](docs/40-49-troubleshooting/41-common-issues.md#engine-api-answers-403-forbidden).
- **Audio normalization fails at startup**: FFmpeg is not installed in the
  stock image. Disable `OUTPACE_HLS_AUDIO_NORMALIZE` and
  `OUTPACE_LIVE_AUDIO_NORMALIZE`, or supply an image with FFmpeg.
- **SRT bind fails at startup**: the stock outpace release binary is built
  without the optional `srt` feature. Leave `OUTPACE_SRT_*` unset or build
  outpace with `--features srt`.
- **A stream does not play**: outpace targets public, unencrypted live
  streams. Check catalog/descriptor errors in the acestream log and try the id
  on `/streams/ace/cid:<id>.ts`.
- **Startup fails while reading `outpace.toml`**: an invalid TOML file, an
  unknown key or an unreadable path stops the engine. Validate from inside the
  container with
  `outpace config check --config "${OUTPACE_CONFIG:-$OUTPACE_DATA_DIR/outpace.toml}"`
  (also pass the supervisor's mode overrides when checking a port-forwarding
  mode) and inspect `outpace config show`.
- **A config value seems ignored**: `OUTPACE_*` environment variables in
  `.env` outrank `outpace.toml`. Use `outpace config show` to see the source
  layer for each property.
- **A TVBus channel does not start**: TVBus is experimental and off by default.
  Set `OUTPACE_ENABLE_TVBUS=1` in `.env`, recreate the `acestream` container and
  use `/streams/tvbus/<id>.ts`. A `no_peers` error means the channel is offline
  or none of its peers accepted a connection within 30 seconds. Inbound TVBus
  TCP stays blocked by the Gluetun firewall, so only outbound UDP/TCP peers
  work; see [24 Advanced configuration](docs/20-29-operation/24-advanced-configuration.md#tvbus-experimental).
- **The engine refuses to start with TVBus on**: private peer mode
  (`OUTPACE_PRIVATE_PEERS`) is incompatible with `OUTPACE_ENABLE_TVBUS=1`; turn
  one of them off.
- **Network diagnostics**: the image bundles `ip`, `ss`, `netstat`, `ifconfig`,
  `bmon`, `nload`, `iftop`, `iperf3`, `mtr`, `ping`, `tcpdump`, `dig`,
  `nslookup` and `jq`; see [42 Diagnostics](docs/40-49-troubleshooting/42-diagnostics.md).

More: [41 Common issues](docs/40-49-troubleshooting/41-common-issues.md) ·
[42 Diagnostics](docs/40-49-troubleshooting/42-diagnostics.md).

## Security notes

- `gluetun.env` holds VPN credentials or WireGuard private keys: gitignored,
  never commit or share it. `.env` is also gitignored.
- The Gluetun control server is bound to `127.0.0.1:8001` inside the shared
  network namespace: only the engine container can reach it and it is not
  published to the host.
- The engine port 6878 is published on the host without authentication;
  restrict it with a host firewall if you do not want it LAN-wide.
- **outpace 1.8.0 lets any caller that can reach the HTTP API change engine
  settings** (`PATCH /properties`) and persist them with
  `POST /properties/save`, including opening listeners, disabling the `Host`
  check, choosing the data directory or configuring a local FFmpeg path. Keep
  the port behind a host firewall or an authenticating reverse proxy unless
  every device that can reach it is trusted. Binding `OUTPACE_BIND` to
  loopback would require a local proxy, since this stack publishes the API
  through Gluetun to LAN clients.
- `/streams` and per-stream status responses can list the IP address of every
  viewer (`client_list`). Anyone who can reach port 6878 can read these
  addresses.
- The engine keeps an optional disk cache under `data/acestream/`; keep
  `OUTPACE_CACHE_TYPE=memory` (the default) to avoid disk writes.
- `OUTPACE_ENABLE_INBOUND=0` prevents inbound peer serving and the peer
  listener. In no-port mode the supervisor enforces it.
- With `OUTPACE_ENABLE_TVBUS=1`, playing a public TVBus channel sends a request
  to that channel's broker, usually over plain HTTP, and connects to the peers
  it names; they see the VPN exit address. TVBus opens random UDP ports and,
  when inbound serving is on, a random TCP port. See
  [24 Advanced configuration](docs/20-29-operation/24-advanced-configuration.md#tvbus-experimental).
- The optional web dashboard has **no authentication**: anyone who can reach
  it can proxy the engine's native API, including `PATCH /properties`, stop
  streams, run broadcasts, cast and read viewer addresses. It binds loopback
  by default (`DASH_HTTP_HOST=127.0.0.1`); use a host firewall or an
  authenticating reverse proxy before exposing it. See
  [25 Web dashboard](docs/20-29-operation/25-web-dashboard.md#security).

## Documentation

Full documentation lives in [`docs/`](docs/intro.md), organized with the
[Johnny Decimal](https://johnnydecimal.com/) scheme. Start at
[docs/intro.md](docs/intro.md):

| Topic | Document |
|---|---|
| Requirements | [11](docs/10-19-getting-started/11-requirements.md) |
| Installation | [12](docs/10-19-getting-started/12-installation.md) |
| Outpace configuration | [13](docs/10-19-getting-started/13-outpace-configuration.md) |
| Gluetun configuration | [14](docs/10-19-getting-started/14-gluetun-configuration.md) |
| First run | [15](docs/10-19-getting-started/15-first-run.md) |
| HTTP API | [21](docs/20-29-operation/21-http-api.md) |
| Clients | [22](docs/20-29-operation/22-clients.md) |
| Maintenance | [23](docs/20-29-operation/23-maintenance.md) |
| Advanced configuration | [24](docs/20-29-operation/24-advanced-configuration.md) |
| Web dashboard | [25](docs/20-29-operation/25-web-dashboard.md) |
| Architecture | [31](docs/30-39-architecture/31-architecture.md) |
| P2P port forwarding | [32](docs/30-39-architecture/32-p2p-port-forwarding.md) |
| Data layout | [33](docs/30-39-architecture/33-data-layout.md) |
| Engine supervisor | [34](docs/30-39-architecture/34-engine-supervisor.md) |
| Common issues | [41](docs/40-49-troubleshooting/41-common-issues.md) |
| Diagnostics | [42](docs/40-49-troubleshooting/42-diagnostics.md) |
| Migration | [43](docs/40-49-troubleshooting/43-migration.md) |
| Repository layout | [51](docs/50-59-development/51-repository-layout.md) |
| The engine image | [52](docs/50-59-development/52-engine-image.md) |
| CI/CD | [53](docs/50-59-development/53-ci-cd.md) |
| Updating outpace | [54](docs/50-59-development/54-updating-outpace.md) |

## Legal

This notice governs the use of miniace-Outpace and is drafted by reference to
Spanish law and applicable European Union law. By cloning, building,
deploying or otherwise using this software you accept it in full.

### 1. Project and scope

miniace-Outpace is a self-hosted software project maintained under the GitHub
handle **BiquinisDonRodrigo**. It provides Docker configuration and supporting
code to run outpace — an independent, open-source implementation of the
AceStream protocol — and to manage VPN connectivity.

An **operator** is the person or organisation that deploys, configures or
controls an instance of the software. The operator selects its sources,
manages its infrastructure and decides who can access its services.

The project publishes software and container images. It does not provide
subscriptions or grant access rights to audiovisual programming.

### 2. Lawful use and operator responsibility

**This repository does not host pirated audiovisual content or supply
unauthorised stream links or playlists. Contributions that facilitate
unlawful access to protected content are not permitted.**

The operator is responsible for the configuration and use of their
deployment, including the sources selected and any content accessed,
downloaded, stored, shared or made available through it.

Operators must ensure that these activities are authorised by the relevant
rights holders or otherwise permitted by applicable law. In Spain, this
includes the rules on copyright and related rights established by
[Royal Legislative Decree 1/1996, approving the Intellectual Property Law](https://www.boe.es/buscar/act.php?id=BOE-A-1996-8930).

The public availability of a URL, playlist, content identifier or hash does
not establish permission to use the associated content. Likewise, permission
to view content does not necessarily include permission to retransmit it or
make it available to others.

### 3. Peer-to-peer operation and third-party services

AceStream-compatible engines are peer-to-peer technologies. Depending on
their operation and configuration, a deployment may receive, cache and upload
data to other participants. Operators must account for this sharing when
assessing their rights and obligations.

Using a VPN does not grant content rights or remove legal obligations.

Third-party software and services, including outpace, Gluetun and the VPN
provider, remain subject to their respective licences, terms and privacy
policies. Those conditions also apply where relevant components are included
in a container image.

### 4. Intellectual property and software licensing

Rights in the original miniace-Outpace code and documentation belong to their
respective authors, including BiquinisDonRodrigo. Third-party code,
trademarks and other materials remain subject to the rights of their
respective owners.

Publication in a public repository does not place the software in the public
domain. Rights to use, reproduce, modify or redistribute software depend on
the permissions expressly granted, applicable platform terms and statutory
rights.

This notice does not replace a software licence, alter third-party licence
conditions or grant rights over audiovisual content, playlists or other
material processed by a deployment.

### 5. Responsibility for container use

By deploying, running or otherwise using a miniace-Outpace container, **you
assume full and exclusive responsibility for your deployment and for
everything carried out with or through that container.**

This responsibility includes, without limitation:

- The configuration, security and access management of your deployment.
- The sources, content identifiers and services you configure.
- Content accessed, downloaded, cached, uploaded, retransmitted or made
  available through the container, including automatic peer-to-peer sharing.
- Compliance with applicable law, intellectual property rights and the terms
  governing the software and services you use.

You are responsible for the legal consequences of actions and omissions
attributable to you in connection with your deployment. The publication or
distribution of miniace-Outpace does not mean that BiquinisDonRodrigo or the
contributors authorise, endorse or assume responsibility for those activities.

To the maximum extent permitted by applicable law, the maintainer and
contributors disclaim liability arising from your use or misuse of the
container. This clause does not exclude liability that cannot lawfully be
excluded — such as liability for intentional wrongdoing, addressed by
[Article 1102 of the Spanish Civil Code](https://www.boe.es/buscar/act.php?id=BOE-A-1889-4763#art1102)
— or transfer responsibility for the maintainer's or contributors' own acts or
omissions to you. Mandatory consumer rights remain unaffected wherever
applicable, including those protected by
[Royal Legislative Decree 1/2007](https://www.boe.es/buscar/act.php?id=BOE-A-2007-20555).

### 6. Acceptance of third-party terms and licences

By running or using a miniace-Outpace container that includes outpace, you
acknowledge and accept the
[GNU Affero General Public License v3.0](https://github.com/outpace-stream/outpace-engine/blob/v1.8.0/LICENSE)
insofar as it applies to outpace, and you must comply with its source-offer
obligations when you redistribute the image. miniace-Outpace does not include
the official closed-source AceStream engine.

You also agree to comply with the licences and terms applicable to the other
software and services included in, required by or used through your
deployment. These include:

- [outpace](https://github.com/outpace-stream/outpace-engine) (AGPL-3.0-or-later).
- [Gluetun](https://github.com/passteque/gluetun/blob/master/LICENSE) (MIT).
- The operating-system packages, runtime, libraries and other dependencies
  included in the container images.
- Your VPN provider and any other external services you configure or use.

Before using a component or service, you must review the terms applicable to
the version and features you use and complete any acceptance procedure
required by its provider. If you do not accept terms required for your
intended use, you must not use the affected component or service.

Each component remains governed by its own licence. This notice does not
relicense third-party software, restrict rights granted by an applicable
open-source licence, or grant permissions that its rights holder has not
provided. Acceptance of software or service terms does not, by itself, supply
any separate consent required under data-protection law.

### 7. Warranties and limits of liability

To the maximum extent permitted by applicable law, the software is provided
**"as is" and "as available"**, without warranties of uninterrupted
operation, accuracy, security or fitness for a particular purpose.

Subject to those legal limits, the maintainer and contributors disclaim
liability for loss or damage arising from an operator's unlawful use,
configuration choices or use of third-party content and services.

Nothing in this notice excludes liability that cannot lawfully be excluded.
Civil, criminal and administrative responsibility is determined by applicable
law and the conduct of each party; this notice does not transfer
responsibility for the maintainer's or contributors' own acts or omissions to
an operator.

### 8. Information-society services and intermediary liability

Where an activity falls within their scope,
[Law 34/2002 on information-society services and electronic commerce (LSSI-CE)](https://www.boe.es/buscar/act.php?id=BOE-A-2002-13758)
and
[Regulation (EU) 2022/2065, the Digital Services Act](https://www.boe.es/buscar/doc.php?id=DOUE-L-2022-81573),
apply. Since 17 February 2024, the liability regime of the DSA (Articles 4–8)
has replaced Articles 12–15 of Directive 2000/31/EC, to which Articles 14–17
LSSI-CE correspond.

Any exemption or limitation of intermediary liability depends on the actual
activity performed and compliance with the relevant statutory conditions — for
example, Article 17 LSSI-CE requires diligent removal or disabling of links
upon effective knowledge of unlawfulness. Describing software as a technical
tool or referring to external sources does not, by itself, establish
entitlement to an exemption. Applicable duties to act upon knowledge of
unlawful content, comply with lawful orders or provide identifying and
contact information remain unaffected.

### 9. Privacy and personal data

Self-hosting does not mean that no personal data is processed. Network
connections, IP addresses, peer identifiers, requests and operational logs may
involve personal data. A deployment also communicates with third-party
services and peer networks, and can retain logs and cached data on the
operator's infrastructure.

Where
[Regulation (EU) 2016/679 (GDPR)](https://www.boe.es/buscar/doc.php?id=DOUE-L-2016-80807)
and
[Spanish Organic Law 3/2018 (LOPDGDD)](https://www.boe.es/buscar/act.php?id=BOE-A-2018-16673)
apply, the operator must fulfil the obligations corresponding to their actual
role. An operator determining the purposes and means of processing personal
data must meet the applicable controller obligations, including lawful
processing, transparency, security, retention limits and respect for
data-subject rights.

Each third-party provider remains responsible for its own applicable
obligations. Downloading or running the software does not constitute consent
to personal-data processing.

### 10. Reports, applicable law and updates

Concerns about material published in this repository may be reported through
the [project issue tracker](https://github.com/BiquinisDonRodrigo/miniace-Outpace/issues).
Reports should identify the affected repository location and explain the
alleged infringement; they will be reviewed and appropriate action taken
where warranted. Issues are public — do not include confidential information
or unnecessary personal data.

This notice is drafted by reference to Spanish law and applicable European
Union law. Mandatory rules applicable in other jurisdictions, and the rules
determining applicable law and competent courts, remain unaffected.

Updates to this notice will be published in the repository. Publication of
an update does not, by itself, retroactively change previously granted
licence rights or waive mandatory statutory rights.

*This notice is provided for information and does not constitute legal
advice.*

## License

The original miniace-Outpace code — the compose stack, the engine image
scripts, and the repository documentation — is released under the
[GNU Affero General Public License v3.0 or later](LICENSE)
(© 2026 BiquinisDonRodrigo).

| Component | Licence / terms |
|---|---|
| miniace-Outpace original code | [AGPL-3.0-or-later](LICENSE) |
| [outpace](https://github.com/outpace-stream/outpace-engine) engine | [AGPL-3.0-or-later](https://github.com/outpace-stream/outpace-engine/blob/v1.8.0/LICENSE); static binary from the official 1.8.0 image, digest-pinned |
| [Gluetun](https://github.com/passteque/gluetun) | [MIT](https://github.com/passteque/gluetun/blob/master/LICENSE) |
| [outpace-dash](https://github.com/outpace-stream/outpace-dash) (optional overlay) | [AGPL-3.0-or-later](https://github.com/outpace-stream/outpace-dash/blob/v0.1.0/LICENSE); upstream image, digest-pinned. Bundles DB-IP IP to Country Lite (CC BY 4.0) and flag-icons (MIT) |
| `debian:bookworm-slim` base image and OS packages | Their respective licences |

miniace-Outpace is an independent project and is not affiliated with,
endorsed by, or connected to the AceStream developers or the outpace
maintainers. All product names, trademarks and registered trademarks are the
property of their respective owners.

## Acknowledgements

- [gluetun](https://github.com/passteque/gluetun) — VPN tunneling and
  optional port forwarding.
- [outpace](https://github.com/outpace-stream/outpace-engine) by
  [@jamezrin](https://github.com/jamezrin) — the Rust AceStream-compatible
  engine this stack is built on. All credit for the engine and its protocol
  work belongs to its author.
- [outpace-dash](https://github.com/outpace-stream/outpace-dash) — the optional
  web dashboard shipped by the Compose overlay.
- [AceStream](https://www.acestream.org/) — the protocol and ecosystem this
  stack interoperates with.
