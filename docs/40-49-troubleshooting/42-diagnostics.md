# 42 Diagnostics

All commands run from the repository root. The `acestream` container shares
Gluetun's network namespace, so commands run with `docker compose exec
acestream ...` inspect the VPN interface and the engine's real traffic.

The image includes these diagnostics in addition to the runtime tools:

| Tool | Commands / packages | Use |
|---|---|---|
| Interfaces and routes | `ip` (`iproute2`), `ifconfig`/`netstat` (`net-tools`) | Addresses, routes, counters, sockets |
| Interface monitors | `bmon`, `nload` | Live per-interface bandwidth |
| Per-connection monitor | `iftop` | Bandwidth grouped by remote host |
| Bandwidth test | `iperf3` | Throughput against a server you control |
| Path/latency tests | `mtr` (`mtr-tiny`), `ping` (`iputils-ping`) | Route, latency and packet loss |
| Packet capture | `tcpdump` | Bounded traffic capture/filtering |
| DNS | `dig`, `nslookup` (`dnsutils`) | Resolution and DNS server checks |
| JSON inspection | `jq` | Read outpace and Gluetun JSON responses |

Debian Bookworm has no package named `ifmon`; `iftop` covers per-connection
monitoring and `bmon`/`nload` cover per-interface monitoring. `tcpdump` and
other diagnostic tools run with the container's default capabilities; if your
engine restricts them, grant the needed capability only while diagnosing.

## Stack status

```sh
docker compose ps
docker compose logs --tail=100 gluetun acestream
```

## Port-forwarding mode and forwarded port

```sh
docker compose exec acestream cat /tmp/gluetun/port_forwarding
docker compose exec acestream curl -s http://127.0.0.1:8001/v1/vpn/status
docker compose exec acestream curl -s http://127.0.0.1:8001/v1/portforward
docker compose exec acestream cat /tmp/gluetun/forwarded_port
docker compose exec acestream cat /tmp/gluetun/static_port
docker compose exec acestream cat /tmp/miniace-outpace/gluetun_p2p_port
docker compose exec acestream cat /tmp/miniace-outpace/active_p2p_port
docker compose logs gluetun | grep -iE "forwarded port|firewall|gluetun wrapper"
```

`port_forwarding` contains `on`, `static` or `off`:

- `on`: `/v1/portforward` and `forwarded_port` hold the announced port.
- `static`: `static_port` holds the fixed provider-assigned port and
  `/v1/portforward` is intentionally unused (Gluetun runs in no-port mode).
- `off`: there is no forwarded port to inspect; `active_p2p_port` is absent.

## Engine

```sh
docker compose exec acestream /opt/miniace-outpace/outpace --version
docker compose exec acestream /opt/miniace-outpace/healthcheck.sh
docker compose exec acestream curl -fsS http://127.0.0.1:6878/healthz
docker compose exec acestream curl -s \
  'http://127.0.0.1:6878/server/api?method=get_version'
docker compose exec acestream curl -fsS http://127.0.0.1:6878/engine | jq .
docker compose logs acestream | grep -E "engine:|outpace:"
```

`/healthz` returns `ok` while the daemon is running. `get_version` is the
AceStream-compatible control route; outpace reports its own version. In 1.6.0,
`GET /engine` summarizes version, uptime, memory, enabled features, port
mapping, reachability, DHT state and traffic totals without starting a stream.

Inspect configuration and runtime properties:

```sh
# Effective startup values and their source layers
docker compose exec acestream sh -c \
  'outpace config show --config "${OUTPACE_CONFIG:-$OUTPACE_DATA_DIR/outpace.toml}"'

# Validate without starting the engine
docker compose exec acestream sh -c \
  'outpace config check --config "${OUTPACE_CONFIG:-$OUTPACE_DATA_DIR/outpace.toml}"'

# Runtime property view (unauthenticated API)
docker compose exec acestream curl -fsS http://127.0.0.1:6878/properties | jq .
```

## Active streams, peers and events

```sh
docker compose exec acestream curl -s http://127.0.0.1:6878/streams
docker compose exec acestream curl -s \
  http://127.0.0.1:6878/streams/ace/<id>/status
docker compose exec acestream curl -s \
  http://127.0.0.1:6878/streams/ace/<id>/peers | jq .
docker compose exec acestream curl -s \
  http://127.0.0.1:6878/streams/ace/<id>/pieces | jq .
docker compose exec acestream curl -s \
  http://127.0.0.1:6878/streams/ace/<id>/log | jq .
docker compose exec acestream curl -s http://127.0.0.1:6878/broadcasts | jq .
docker compose exec acestream curl -s http://127.0.0.1:6878/support | jq .
docker compose exec acestream curl -sN --max-time 5 http://127.0.0.1:6878/events | head -n 20
```

`/streams` lists shared sessions with their network, id and client count.
The per-stream `/status` route exposes counters such as `speed_up`,
`speed_down`, `uploaded` and `peers` while the session is active. The 1.6.0
read-only routes show connected peers, the live piece window and recent events.

## Interfaces, routes and sockets

Identify the interfaces first. The container shares Gluetun's network
namespace, so the VPN interface and Docker interfaces are visible here:

```sh
docker compose exec acestream ip -br address
docker compose exec acestream ip route
docker compose exec acestream ip -s link show <iface>
docker compose exec acestream ss -tunap
docker compose exec acestream netstat -tunap
```

Use the interface that carries the VPN traffic (for example `tun0` for a
tunnel interface; confirm from `ip -br address` and the default route) when
choosing an interface for the monitors below. `ifconfig` is available from
`net-tools` if you prefer the traditional display.

## Bandwidth and connection monitoring

```sh
# Per-interface live bandwidth (bmon -p selects interfaces by pattern; omit -p
# or <iface> to see all interfaces)
docker compose exec acestream bmon -p '<iface>'
docker compose exec acestream nload <iface>

# Per-connection bandwidth, numeric hosts/ports, no DNS lookups
docker compose exec acestream iftop -i <iface> -n -P
```

`bmon` and `nload` show received/sent rates for one interface; `iftop` groups
current throughput by remote endpoint so you can see which peers consume
bandwidth. Interactive monitors need a TTY, so run them directly in your
terminal, not through a non-interactive script.

For one-off interface counters when an interactive UI is not available:

```sh
docker compose exec acestream cat /proc/net/dev
docker compose exec acestream ip -s link show <iface>
```

## Throughput tests with iperf3

Use an `iperf3` server you control that is reachable through the VPN. Do not
use arbitrary public servers, and avoid running saturation tests during
important playback: they can temporarily affect active streams.

```sh
# Download direction (server -> container, reported by the client)
docker compose exec acestream iperf3 -c <iperf-server> -t 15

# Reverse direction (container -> server)
docker compose exec acestream iperf3 -c <iperf-server> -R -t 15

# UDP test with a capped target rate (example: 20 Mbit/s)
docker compose exec acestream iperf3 -c <iperf-server> -u -b 20M -t 15
```

Compare results with and without the VPN if needed, and remember that a VPN
throughput test measures the tunnel path between the container and your test
server, not the peer swarm's health for a particular stream.

## DNS, latency and routes

```sh
docker compose exec acestream dig example.com
docker compose exec acestream nslookup example.com
docker compose exec acestream ping -c 4 <host>
docker compose exec acestream mtr -r -w -c 20 <host>
```

`mtr` combines `traceroute` and `ping` statistics. Intermediate routers often
rate-limit or drop diagnostic replies while forwarding traffic normally; judge
loss at the final destination and along the path where it starts to persist,
not from a single router that answers no probes. DNS failures can also come
from the provider/Gluetun DNS configuration or from a resolver option; check
`cat /etc/resolv.conf` inside the container as well.

## Packet capture

Keep captures short and filtered; avoid capturing unrelated or personal
traffic. `-p` disables promiscuous mode and `-c` bounds the packet count:

```sh
docker compose exec acestream tcpdump -D
docker compose exec acestream tcpdump -p -ni any -c 100 'tcp port 6878'
docker compose exec acestream tcpdump -p -ni <iface> -c 50 'host <ip> and port <port>'
```

Add `-w` to write a capture for offline analysis only when needed, and delete
it afterwards; captures can contain peer addresses and stream metadata.

## Upload throughput

Verify the forwarded port using
[32 P2P port forwarding](../30-39-architecture/32-p2p-port-forwarding.md#verify)
first (or confirm no-port mode has inbound disabled). Then start a playback
session and watch the outpace counters:

```sh
# list active streams and pick one id
docker compose exec acestream curl -s http://127.0.0.1:6878/streams

# poll the session counters (repeat every 5 s)
docker compose exec acestream curl -s \
  http://127.0.0.1:6878/streams/ace/<id>/status
```

`uploaded` is bytes; `speed_up` is KiB/s. For sustained upload in decimal
Mbps, use the change in `uploaded` over a measured interval:

```text
Mbps = (uploaded_end - uploaded_start) * 8 / elapsed_seconds / 1000000
```

Allow a few minutes for the swarm to settle, then compare 10–15 minute
windows on the same stream and VPN server before and after tuning. Record
CPU, memory, disk activity and playback stalls alongside upload. A larger
peer budget only helps when peers request data and the host/VPN has spare
capacity. In no-port mode inbound peers cannot connect, but outbound
reciprocal uploads remain controlled by `OUTPACE_ENABLE_SEEDING`.

Relevant outpace knobs: `OUTPACE_MAX_INBOUND`, `OUTPACE_MAX_INBOUND_PER_STREAM`,
`OUTPACE_MAX_ACTIVE_UPSTREAMS`, `OUTPACE_SEED_STORE_BYTES`,
`OUTPACE_SEED_RETENTION_SECS` and `OUTPACE_PREBUFFER_BYTES`. See
[13 Outpace configuration](../10-19-getting-started/13-outpace-configuration.md).
There is no adaptive slot manager in outpace, so the old
`ACESTREAM_SLOTS_MANAGER_*` variables do not apply.

## Listening sockets

```sh
docker compose exec acestream ss -lntup
```

Expected:

- port forwarding `on`: API port (default 6878), announced P2P port (TCP)
  and loopback RTMP 1935; no static 8621 unless announced;
- port forwarding `static`: API port, the fixed `static_port` (TCP) and
  loopback RTMP 1935;
- port forwarding `off`: API port and loopback RTMP only; no P2P inbound
  listener.

## Disk

```sh
du -sh data/*
du -sh data/acestream/outpace
```

The legacy `data/ipfs/` directory, if present, is no longer used and can be
removed after migration.

## Reporting a problem

Include:

- host OS and architecture (`uname -a`, `getconf PAGESIZE` on ARM);
- the output of `docker compose logs` for the affected service;
- whether the issue appears on first boot or after an update;
- whether `VPN_PORT_FORWARDING` is `on`, `static` or `off`;
- the output of `docker compose exec acestream /opt/miniace-outpace/healthcheck.sh`;
- the engine version and relevant `outpace config show` output (redact secrets)
  and whether a custom `outpace.toml` is in use;
- `docker compose config` if relevant — **redact VPN credentials and any
  provider secrets** before pasting it anywhere.

Open an issue at <https://github.com/BiquinisDonRodrigo/miniace-Outpace/issues>.
