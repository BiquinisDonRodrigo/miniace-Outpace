# 14 Gluetun configuration

Gluetun is configured entirely through `gluetun.env`, which is gitignored.
The tracked template is [gluetun.env.example](../../gluetun.env.example).

## Provider setup

Select your provider and copy its recommended variables from the official
wiki into `gluetun.env`:

- [Gluetun providers](https://github.com/qdm12/gluetun-wiki/tree/main/setup/providers)
- [Gluetun port forwarding](https://github.com/qdm12/gluetun-wiki/blob/main/setup/options/port-forwarding.md)

A typical WireGuard configuration looks like:

```dotenv
VPN_SERVICE_PROVIDER=protonvpn
VPN_TYPE=wireguard
WIREGUARD_PRIVATE_KEY=<your-private-key>
SERVER_COUNTRIES=Netherlands
VPN_PORT_FORWARDING=on
VPN_PORT_FORWARDING_PROVIDER=protonvpn
PORT_FORWARD_ONLY=on
```

Another provider without port forwarding might look like:

```dotenv
VPN_SERVICE_PROVIDER=mullvad
VPN_TYPE=wireguard
WIREGUARD_PRIVATE_KEY=<your-private-key>
WIREGUARD_ADDRESSES=<your-addresses>
SERVER_COUNTRIES=Spain
VPN_PORT_FORWARDING=off
```

The exact variable names come from your provider's wiki page and may change
with Gluetun releases. Do not copy the control server, firewall, DNS or port
publication settings into `gluetun.env`; `docker-compose.yml` owns those.

## Port-forwarding switch

`VPN_PORT_FORWARDING` is the only value the engine reads, and it is forwarded
as a single boolean through the shared Gluetun state volume:

| Value | Effect in outpace |
|---|---|
| `on` | Supervisor waits for Gluetun's announced port, binds `OUTPACE_PEER_LISTEN` to it, follows rotations, and leaves `OUTPACE_ENABLE_INBOUND` as configured in `.env` (default 1). |
| `off` | Supervisor waits for the VPN to report running, then starts outpace with `OUTPACE_ENABLE_INBOUND=0` and `OUTPACE_ENABLE_PORT_MAPPING=0`; it never waits for or watches a port. |

Gluetun's wrapper entrypoint in `gluetun/entrypoint.sh` writes this value to
`/tmp/gluetun/port_forwarding` (host path `data/gluetun/port_forwarding`)
before executing the official `/gluetun-entrypoint`. No VPN credential or
provider option is copied into the engine container.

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
opened by Gluetun's own firewall/NAT-PMP machinery, not by a Compose port
mapping.
