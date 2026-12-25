# 12 Installation

## 1. Clone the repository

```sh
git clone https://github.com/BiquinisDonRodrigo/miniace-Outpace.git
cd miniace-Outpace
```

## 2. Create the configuration files

miniace-Outpace keeps VPN configuration separate from engine configuration:

```sh
cp .env.example .env
cp gluetun.env.example gluetun.env
```

### Configure Gluetun

Edit `gluetun.env` and configure your VPN provider. See the recipes in
[14 Gluetun configuration](14-gluetun-configuration.md) and the official
Gluetun wiki:

- [Provider setup](https://github.com/qdm12/gluetun-wiki/tree/main/setup/providers)
- [Port-forwarding options](https://github.com/qdm12/gluetun-wiki/blob/main/setup/options/port-forwarding.md)

Use `VPN_PORT_FORWARDING=on` for providers with Gluetun-native port forwarding
and the provider-specific options configured; use
`VPN_PORT_FORWARDING=static` plus `VPN_PORT_FORWARDING_STATIC_PORT` for a
manually assigned fixed port such as AirVPN; otherwise leave it `off`.
`gluetun.env` is gitignored and usually contains secrets.

### Configure outpace (optional)

`.env` carries every outpace 1.6.0 environment setting with documented
defaults. You can normally leave it unchanged; see
[13 Outpace configuration](13-outpace-configuration.md) for tuning. An
optional TOML config file can live at
`data/acestream/outpace/outpace.toml`; environment variables in `.env` take
precedence over it. Leave the file absent for engine defaults.

## 3. Start the stack

With the prebuilt image from GHCR (public, no authentication needed):

```sh
docker compose up -d
```

To build the image locally instead (no registry access needed):

```sh
docker compose up -d --build
```

## 4. Watch the first boot

```sh
docker compose ps
docker compose logs -f gluetun acestream
```

Then follow [15 First run](15-first-run.md).

## Update

```sh
docker compose pull
docker compose up -d
```

The outpace identity, optional `outpace.toml`, descriptor cache and optional
disk cache live in `data/acestream/` (bind mounts) and survive recreates.
Runtime `/properties` changes are kept only in memory unless saved with
`POST /properties/save`.

The same `latest` tag is published for amd64, arm64 and armv7; Docker picks
the matching manifest for the host.

## Uninstall

```sh
docker compose down
rm -rf data/    # optional: deletes outpace identity/cache and Gluetun state
```

## Migrating from an older version

Versions that included Kubo, IPFS/IPNS playlist sync or a built-in playlist
server should follow [43 Migration](../40-49-troubleshooting/43-migration.md).
Existing `data/ipfs/`, `data/playlists/` and `data/sources.json` are no longer
read.
