# 15 First run

The first boot waits for Gluetun to establish the VPN. If port forwarding is
enabled (`on` or `static`), it also waits for a valid P2P port. There is no
playlist sync or IPFS initialization anymore; the engine starts as soon as
its mode allows.

## What happens, in order

1. **gluetun** loads `gluetun.env`, publishes `VPN_PORT_FORWARDING=on|off|static`
   (and the fixed port in `static` mode) to the shared state volume and starts
   the official entrypoint. It connects the VPN and, in `on` mode, requests
   the provider's forwarded port; in `static` mode the wrapper allows the
   configured port on the tunnel firewall and starts Gluetun with native port
   forwarding off.
2. **acestream** waits for the Gluetun control API.
   - with port forwarding `on`: it waits until Gluetun reports a valid port,
     then starts outpace bound to that port;
   - with port forwarding `static`: it waits until Gluetun reports the VPN
     running and reads the fixed port, then starts outpace bound to it;
   - with port forwarding `off`: it waits until Gluetun reports the VPN
     running, then starts outpace with inbound serving disabled.
3. The outpace HTTP API answers `/healthz` once the daemon is up.

## Verification checklist

Both containers are running:

```sh
docker compose ps
```

Check Gluetun's state and the engine:

```sh
docker compose logs gluetun
docker compose logs acestream
```

In `on` mode, Gluetun announced a port and the engine bound it:

```sh
docker compose logs gluetun | grep -i "forwarded port"
docker compose logs acestream | grep "starting outpace"
```

In `static` mode, the wrapper wrote the fixed port and the engine bound it:

```sh
docker compose logs acestream | grep "static forwarded port"
docker compose exec acestream cat /tmp/gluetun/static_port
```

In `off` mode, the log says the engine starts with inbound disabled:

```sh
docker compose logs acestream | grep "inbound disabled"
```

The engine reports healthy and its startup configuration is valid:

```sh
docker compose exec acestream /opt/miniace-outpace/outpace --version
docker compose exec acestream /opt/miniace-outpace/healthcheck.sh
docker compose exec acestream curl -fsS http://127.0.0.1:6878/healthz
docker compose exec acestream sh -c \
  'outpace config check --config "${OUTPACE_CONFIG:-$OUTPACE_DATA_DIR/outpace.toml}"'
```

Listening sockets inside the shared network namespace (replace `<PORT>` with
the announced port when port forwarding is enabled):

```sh
docker compose exec acestream ss -lntup | grep -E "6878|<PORT>"
```

In `off` mode only the HTTP API (and loopback RTMP, when idle) should be
listening; there must be no P2P inbound listener such as 8621.

## Point a client at it

Use `http://<HOST>:6878/ace/getstream?id=<hash>` or the native
`/streams/ace/cid:<content-id>` endpoint. Playlists are managed by an external
project that can point at these endpoints. See
[21 HTTP API](../20-29-operation/21-http-api.md) and
[22 Clients](../20-29-operation/22-clients.md).

If something does not start, see
[41 Common issues](../40-49-troubleshooting/41-common-issues.md).
