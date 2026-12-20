# 14 Gluetun configuration

Gluetun is configured entirely through `gluetun.env`, which is gitignored.
The tracked template is [gluetun.env.example](../../gluetun.env.example).

## Provider setup

Select your provider and copy its recommended variables from the official
wiki into `gluetun.env`:

- [Gluetun providers](https://github.com/qdm12/gluetun-wiki/tree/main/setup/providers)
- [Gluetun port forwarding](https://github.com/qdm12/gluetun-wiki/blob/main/setup/options/port-forwarding.md)

The exact variable names come from your provider's wiki page and may change
with Gluetun releases. Do not copy the control server, Compose-owned firewall
(`FIREWALL_INPUT_PORTS`) or network settings into `gluetun.env`;
`docker-compose.yml` owns those. In `static` port-forwarding mode the wrapper
adds the fixed port to `FIREWALL_VPN_INPUT_PORTS` automatically, so you do not
need to repeat it there.

## ProtonVPN (WireGuard + port forwarding)

Generate a WireGuard configuration in the ProtonVPN account dashboard. Before
downloading it, enable **NAT-PMP (Port Forwarding)** under *Select VPN
options*; port forwarding requires that option. Copy the `PrivateKey` value
and configure `gluetun.env`:

```dotenv
VPN_SERVICE_PROVIDER=protonvpn
VPN_TYPE=wireguard
WIREGUARD_PRIVATE_KEY=<your-private-key>
SERVER_COUNTRIES=Netherlands
VPN_PORT_FORWARDING=on
VPN_PORT_FORWARDING_PROVIDER=protonvpn
PORT_FORWARD_ONLY=on
```

- `PORT_FORWARD_ONLY=on` selects port-forwarding/P2P servers. Remove it if
  your plan or region does not offer P2P servers.
- Keep `VPN_PORT_FORWARDING_PORTS_COUNT=1` (default): outpace listens on a
  single P2P port.
- Optional filters (`SERVER_CITIES`, `SERVER_REGIONS`, `SERVER_HOSTNAMES`,
  `FREE_ONLY`, `STREAM_ONLY`, …) are documented on the
  [ProtonVPN Gluetun wiki page](https://github.com/qdm12/gluetun-wiki/blob/main/setup/providers/protonvpn.md).
- For OpenVPN instead of WireGuard, use `VPN_TYPE=openvpn` with
  `OPENVPN_USER`/`OPENVPN_PASSWORD` and append `+pmp` to the OpenVPN username
  as described by the ProtonVPN wiki.

`VPN_PORT_FORWARDING=on` makes Gluetun negotiate the forwarded port and write
it to `/tmp/gluetun/forwarded_port`; outpace reads it through Gluetun's control
API, binds it, and follows rotations automatically. Verify with:

```sh
docker compose logs gluetun | grep -i "forwarded port"
docker compose logs acestream | grep "starting outpace"
docker compose exec acestream curl -s http://127.0.0.1:8001/v1/portforward
```

## AirVPN (WireGuard + static forwarded port)

AirVPN does not use Gluetun's native port-forwarding provider code. Instead:

1. In the AirVPN Client Area, generate a WireGuard configuration and copy
   `WIREGUARD_PRIVATE_KEY`, `WIREGUARD_PRESHARED_KEY` and
   `WIREGUARD_ADDRESSES`. Remove the IPv6 address from `WIREGUARD_ADDRESSES`
   if your Docker setup does not support IPv6.
2. Reserve a port in the AirVPN Client Area (*Forwarded Ports*,
   <https://airvpn.org/ports/>).
3. Configure `gluetun.env`:

```dotenv
VPN_SERVICE_PROVIDER=airvpn
VPN_TYPE=wireguard
WIREGUARD_PRIVATE_KEY=<your-private-key>
WIREGUARD_PRESHARED_KEY=<your-preshared-key>
WIREGUARD_ADDRESSES=<your-ipv4-address>/32
SERVER_COUNTRIES=Netherlands
VPN_PORT_FORWARDING=static
VPN_PORT_FORWARDING_STATIC_PORT=<reserved-port>
```

- `VPN_PORT_FORWARDING=static` and `VPN_PORT_FORWARDING_STATIC_PORT` are
  interpreted by the `gluetun/entrypoint.sh` wrapper. The wrapper validates
  the port, publishes it to the shared volume, adds it to
  `FIREWALL_VPN_INPUT_PORTS`, and starts Gluetun with `VPN_PORT_FORWARDING=off`
  so Gluetun does not try to negotiate a port unsupported for AirVPN.
- Do not add the port to `FIREWALL_VPN_INPUT_PORTS` yourself; the wrapper
  merges it automatically while preserving any entries you already have.
- The static port does not rotate. If you change it, or change any VPN
  setting, recreate both services (see below).
- Optional server filters (`SERVER_REGIONS`, `SERVER_CITIES`,
  `SERVER_NAMES`, …) follow the
  [AirVPN Gluetun wiki page](https://github.com/qdm12/gluetun-wiki/blob/main/setup/providers/airvpn.md).

Verify:

```sh
docker compose exec acestream cat /tmp/gluetun/port_forwarding   # static
docker compose exec acestream cat /tmp/gluetun/static_port       # <reserved-port>
docker compose logs gluetun | grep -iE "firewall|error"
docker compose logs acestream | grep "starting outpace"
docker compose exec acestream ss -lntup | grep -E "6878|<reserved-port>"
```

## Other providers and port-forwarding modes

Every provider supported by Gluetun fits one of three modes:

| Mode | Providers | Behaviour |
|---|---|---|
| `VPN_PORT_FORWARDING=on` | Native Gluetun integrations: ProtonVPN, PIA, PrivateVPN, Perfect Privacy, … | Gluetun negotiates and announces the port; outpace binds it and restarts on rotations. Set the provider-specific options from its Gluetun wiki page (for example `VPN_PORT_FORWARDING_PROVIDER`). |
| `VPN_PORT_FORWARDING=static` | Providers with a manually assigned/fixed port (AirVPN and similar) | Set `VPN_PORT_FORWARDING_STATIC_PORT`. The wrapper allows it on the tunnel firewall; outpace binds it once the VPN is running. |
| `VPN_PORT_FORWARDING=off` | Providers without port forwarding | Outpace runs outbound-only with inbound serving disabled. |

A provider without port forwarding might look like:

```dotenv
VPN_SERVICE_PROVIDER=mullvad
VPN_TYPE=wireguard
WIREGUARD_PRIVATE_KEY=<your-private-key>
WIREGUARD_ADDRESSES=<your-addresses>
SERVER_COUNTRIES=Spain
VPN_PORT_FORWARDING=off
```

Switching provider or mode requires editing `gluetun.env` and recreating both
services so the mode file and the engine restart together:

```sh
docker compose up -d
```

`.env` (outpace settings) does not need to change when you switch providers.

## Port-forwarding switch

`VPN_PORT_FORWARDING` is read by the Gluetun wrapper and published to the
shared Gluetun state volume; the engine reads it only after the Gluetun
control API answers:

| Value | Effect in outpace |
|---|---|
| `on` | Supervisor waits for Gluetun's announced port, binds `OUTPACE_PEER_LISTEN` to it, follows rotations, and leaves `OUTPACE_ENABLE_INBOUND` as configured in `.env` (default 1). |
| `static` | Supervisor waits for Gluetun to report the VPN running, reads the fixed port from `/tmp/gluetun/static_port`, binds `OUTPACE_PEER_LISTEN` to it, and watches the file for changes. It does not query Gluetun's port-forwarding API. |
| `off` | Supervisor waits for the VPN to report running, then starts outpace with `OUTPACE_ENABLE_INBOUND=0` and `OUTPACE_ENABLE_PORT_MAPPING=0`; it never waits for or watches a port. |

Gluetun's wrapper entrypoint in `gluetun/entrypoint.sh` writes the mode to
`/tmp/gluetun/port_forwarding` (host path `data/gluetun/port_forwarding`) and
in `static` mode writes the fixed port to `/tmp/gluetun/static_port`
(`data/gluetun/static_port`) before executing the official
`/gluetun-entrypoint`. In `static` mode it also exports
`VPN_PORT_FORWARDING=off` and appends the fixed port to
`FIREWALL_VPN_INPUT_PORTS` for Gluetun. No VPN credential or provider option
is copied into the engine container.

If you change `VPN_PORT_FORWARDING`, recreate both services so the engine
also restarts:

```sh
docker compose up -d
```

## Integration settings owned by Compose

`docker-compose.yml` sets these Gluetun variables regardless of
`gluetun.env`:

| Variable | Value | Why |
|---|---|---|
| `HTTP_CONTROL_SERVER_ADDRESS` | `127.0.0.1:8001` | Control API reachable only from containers sharing Gluetun's network namespace |
| `HTTP_CONTROL_SERVER_AUTH_DEFAULT_ROLE` | `{"auth":"none"}` | Loopback-only control API without auth |
| `HEALTH_TARGET_ADDRESSES` | `cloudflare.com:80` | Gluetun health/disconnect detection |
| `FIREWALL_INPUT_PORTS` | `6878` | Allow LAN clients to reach the published engine API |
| `TZ` | `${TZ:-Europe/Madrid}` | Container timezone |

Gluetun runs on the Compose default network. There is no Kubo or other
Docker-network service for the engine to reach, so `DOCKER_SUBNET` and
`FIREWALL_OUTBOUND_SUBNETS` are not needed: all engine egress goes through
the VPN tunnel.

## Port publication

Only the engine HTTP API is published by Gluetun:

```yaml
ports:
  - "${ACESTREAM_HTTP_PORT:-6878}:6878"
```

`ACESTREAM_HTTP_PORT` changes the host port; the container port remains the
last component of `OUTPACE_BIND` (default 6878). The P2P forwarded port is
opened by Gluetun's own firewall/NAT-PMP machinery (or by the wrapper's
`FIREWALL_VPN_INPUT_PORTS` entry in `static` mode), not by a Compose port
mapping.
