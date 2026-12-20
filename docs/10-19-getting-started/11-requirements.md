# 11 Requirements

## Host

| Item | Requirement |
|---|---|
| CPU architecture | **x86_64 / amd64, arm64 / aarch64 or armv7 (armhf).** The image is built for `linux/amd64`, `linux/arm64` and `linux/arm/v7`; the engine is [outpace](https://github.com/outpace-stream/outpace-engine) |
| OS | Linux with Docker Engine and Docker Compose v2 |
| Kernel | `/dev/net/tun` available (granted to gluetun via `devices:`); `NET_ADMIN` capability (granted in `docker-compose.yml`) |
| Ports | One free TCP port on the host, by default **6878** (engine HTTP API, published through Gluetun) |
| Disk | Image space plus the outpace data under `data/acestream/` and Gluetun state under `data/gluetun/` |
| Network | Outbound internet access; LAN or Tailscale clients able to reach the published engine port |

Docker Desktop on Linux and macOS works on both amd64 and arm64 hosts. On
32-bit ARM, outpace is supported but has less headroom for concurrent
streams; see [13 Outpace configuration](13-outpace-configuration.md).

outpace does not embed the Android libraries that make some third-party ARM
AceStream images fail on 16 KiB-page kernels, but 16 KiB-page support is not
formally qualified upstream. If you run a kernel built for 16 KiB pages,
verify playback before relying on it.

## VPN provider

Gluetun supports many providers; configure yours using the official wiki:

- [Provider setup](https://github.com/qdm12/gluetun-wiki/tree/main/setup/providers)
- [Port-forwarding options](https://github.com/qdm12/gluetun-wiki/blob/main/setup/options/port-forwarding.md)

You need provider credentials (and, where applicable, a WireGuard
configuration or OpenVPN credentials) placed only in `gluetun.env`. Some
providers require a paid plan for port forwarding; others do not offer port
forwarding at all. Ready-to-use recipes for ProtonVPN and AirVPN are in
[14 Gluetun configuration](14-gluetun-configuration.md).

Port forwarding is optional and has three modes:

- **`VPN_PORT_FORWARDING=on`** — Gluetun-native port forwarding (ProtonVPN,
  PIA, PrivateVPN, Perfect Privacy, …): Gluetun negotiates a forwarded port
  and outpace binds only that port.
- **`VPN_PORT_FORWARDING=static`** — provider-assigned fixed port (for example
  AirVPN), configured with `VPN_PORT_FORWARDING_STATIC_PORT`; the wrapper
  allows it on the tunnel firewall and outpace binds it after the VPN is
  running.
- **`VPN_PORT_FORWARDING=off`** — Gluetun still tunnels all traffic and keeps
  the kill switch; outpace runs outbound-only with inbound serving disabled
  and does not wait for a port.

There is no bundled playlist source requirement: playlist management is
handled by an external project through the engine HTTP API. See
[21 HTTP API](../20-29-operation/21-http-api.md).

## Image registry access

The `acestream` image is published publicly to GHCR as
`ghcr.io/biquinisdonrodrigo/miniace-outpace`: `docker compose up -d` pulls it
with no authentication.

Building locally (`docker compose up -d --build`) avoids GHCR entirely.

## Legal

miniace-Outpace uses [outpace](https://github.com/outpace-stream/outpace-engine),
an independent open-source Rust implementation of the public AceStream live
path, licensed under **AGPL-3.0-or-later**. The image copies the outpace
binary from the official multi-arch image pinned by digest; the corresponding
source is published by the outpace project. It is not the official AceStream
engine.

AceStream is a trademark of its respective owners. miniace-Outpace is not
affiliated with, endorsed by, or connected to the AceStream developers or to
the outpace maintainers. The operator remains responsible for complying with
the licences and terms of every component and service they use.
