# 52 The engine image

`images/outpace/` is the only custom image in the stack. It bundles the
outpace engine and the Gluetun/VPN supervisor in a single container and is
built for `linux/amd64`, `linux/arm64` and `linux/arm/v7`.

## Dockerfile

- Stage `outpace`: `ghcr.io/outpace-stream/outpace-engine@sha256:4781134120f7601d663a63e0ce556c3015e7b3da461bcf564aa8853cf32c68c6`,
  the 1.8.0 multi-arch index digest. It provides the static `outpace` binary
  and its AGPL-3.0 licence.
- Final base: `debian:bookworm-slim` pinned by digest. No Python runtime.
- Installs `bash`, `ca-certificates`, `curl`, `iproute2`, `net-tools`, `bmon`,
  `nload`, `iftop`, `iperf3`, `mtr-tiny`, `iputils-ping`, `tcpdump`, `dnsutils`
  and `jq`; no Python packages and no engine tarball are downloaded.
  `iproute2` provides `ss`/`ip`, `net-tools` provides `netstat`/`ifconfig`,
  `bmon`/`nload` monitor interfaces, `iftop` monitors connections, `iperf3`
  measures throughput, `mtr-tiny`/`iputils-ping` diagnose routes and latency,
  `tcpdump` captures traffic, `dnsutils` provides `dig`/`nslookup` and `jq`
  reads JSON. Debian Bookworm has no `ifmon` package; `iftop` covers
  per-connection monitoring and `bmon -p 'tun0'` selects an interface by
  pattern.
- Copies `outpace` to `/opt/miniace-outpace/outpace` and symlinks it as
  `/usr/local/bin/outpace` so `outpace` works from `PATH`; copies the licence
  to `/usr/share/doc/outpace/LICENSE` and the image notice to
  `/usr/share/doc/outpace/NOTICE`.
- Copies `entrypoint.sh`, `outpace.sh` and `healthcheck.sh` to
  `/opt/miniace-outpace/`.
- Does **not** copy the upstream image's `/usr/share/outpace/image-defaults.toml`
  or its `OUTPACE_DEFAULTS_FILE`/`OUTPACE_CONFIG` environment defaults. This
  stack's Compose environment and supervisor supply the integration defaults.
- Defaults in the image: `OUTPACE_BIND=0.0.0.0:6878`,
  `OUTPACE_DATA_DIR=/acestream/outpace`, Gluetun control/state paths
  (`GLUETUN_CONTROL_BASE`, `GLUETUN_PORT_FILE`, `GLUETUN_PORT_FORWARDING_FILE`,
  `GLUETUN_STATIC_PORT_FILE`) and `PORT_WATCH_INTERVAL_S=10`. The supervisor
  resolves an unset/empty `OUTPACE_CONFIG` to
  `/acestream/outpace/outpace.toml` and passes it to `outpace serve --config`.
  Every `OUTPACE_*` setting can be overridden from `.env`.
- Healthcheck: runs `/opt/miniace-outpace/healthcheck.sh`, which asks outpace's
  own `healthcheck` command about the configured `OUTPACE_BIND` endpoint.
- Entrypoint: `/opt/miniace-outpace/entrypoint.sh`.

The outpace binary is static (musl), so the same artifact runs on the glibc
base image. The image is tagged
`ghcr.io/biquinisdonrodrigo/miniace-outpace:latest`.

Pin only an upstream **release** tag (`X.Y.Z`). Its index contains
`linux/amd64`, `linux/arm64` and `linux/arm/v7`. The upstream `edge` and
`sha-<commit>` tags are built for `linux/amd64` only; using one makes the
ARM stages fail with `no match for platform in manifest`.

## entrypoint.sh

Sources `outpace.sh`, validates integration configuration, clears per-run
state markers, then starts:

- `start_engine &` — the outpace supervisor;
- `port_watch_loop &` — the port rotation/change watcher (active with port
  forwarding `on` or `static`);
- `wait` — stays in the foreground. A `TERM`/`INT` trap stops both loops and
  outpace cleanly.

Unlike earlier versions, there is no Python foreground process and no
playlist server. The container exits only on shutdown, not when a queued
playlist script exits.

## outpace.sh

Pure function and variable definitions (no side effects when sourced):

| Function | Role |
|---|---|
| `validate_outpace_config` | Rejects malformed integration values and missing binary |
| `outpace_alive` | Runs outpace's own `healthcheck` against `OUTPACE_BIND` |
| `OUTPACE_CONFIG_PATH` | Uses `OUTPACE_CONFIG` when non-empty, else `$OUTPACE_DATA_DIR/outpace.toml` |
| `query_gluetun_vpn_status` | Reads `/v1/vpn/status`, marks control API seen |
| `query_gluetun_port` | Resolves the announced port for mode `on` (control API → status file fallback) |
| `query_static_port` | Reads and validates `/tmp/gluetun/static_port` for mode `static` |
| `current_forwarded_port` | Returns the current port for `on`/`static` |
| `read_port_forwarding_mode` | Reads `on`/`off`/`static` published by the Gluetun wrapper |
| `is_valid_port` | Validates a TCP port number |
| `outpace_pids` / `stop_engine` / `sweep_engine_leftovers` | Process management via `/proc` (the image ships no `ps`) |
| `start_outpace` | Spawns `outpace serve --config "$OUTPACE_CONFIG_PATH"` with integration overrides and the `.env` environment |
| `start_engine` | Supervisor loop: wait for Gluetun, resolve mode/port, spawn, readiness probe, backoff |
| `port_watch_loop` | In port-forwarding mode, detects rotations and stops the engine |
| `engine_init` | Validates integration configuration, creates data/cache dirs, logs config path, clears per-run state |

The supervisor forces `OUTPACE_ENABLE_PORT_MAPPING=0` (Gluetun owns
NAT-PMP/UPnP), sets `OUTPACE_PEER_LISTEN=0.0.0.0:<port>` when port forwarding
is `on` or `static`, and forces `OUTPACE_ENABLE_INBOUND=0` when it is `off`.
It no longer forces `OUTPACE_ACE_COMPAT=1`; the default comes from
`.env.example`/Compose but can be disabled. The engine itself validates the
effective TOML/environment configuration at startup. Behavior details in
[32 P2P port forwarding](../30-39-architecture/32-p2p-port-forwarding.md).

The diagnostic tools are installed in the final stage and are available on all
three architectures. `iperf3` only provides its client; an operator supplies a
separate controlled server. No diagnostic package run as a daemon is enabled
at startup; all tools are invoked on demand with `docker compose exec`.

## Gluetun wrapper

`gluetun/entrypoint.sh` is mounted read-only into the Gluetun container and
used as its entrypoint. It interprets `VPN_PORT_FORWARDING` (`on`, `off` or
`static`), atomically writes the mode to `/tmp/gluetun/port_forwarding` and,
in `static` mode, the validated `VPN_PORT_FORWARDING_STATIC_PORT` to
`/tmp/gluetun/static_port`. In `static` mode it starts Gluetun with
`VPN_PORT_FORWARDING=off` and appends the port to
`FIREWALL_VPN_INPUT_PORTS`; it never copies any VPN credential to the engine
container.

## Build and test locally

```sh
docker compose build acestream                  # build with the compose context
docker compose up -d --build                    # rebuild and run the whole stack
docker build -t miniace-outpace-test images/outpace     # image only
```

To build the multi-arch manifest locally (requires Buildx and QEMU for the
ARM targets):

```sh
docker buildx build \
  --platform linux/amd64,linux/arm64,linux/arm/v7 \
  -t miniace-outpace-test images/outpace
```

See [53 CI/CD](53-ci-cd.md) for the published platforms.

## Validation checklist

Before publishing a new outpace digest or engine change:

1. Build all three platforms:
   `docker buildx build --platform linux/amd64,linux/arm64,linux/arm/v7 images/outpace`.
2. Confirm `/opt/miniace-outpace/outpace --version` reports `1.8.0` and all
   diagnostic binaries (`iperf3`, `iftop`, `nload`, `mtr`, `tcpdump`, `dig`,
   `ping`, `jq`, `bmon`, `netstat`, `ss`) are present on each architecture.
3. amd64: start the stack with a real VPN or a mock Gluetun control API and
   confirm `/healthz` on the configured API port.
4. Validate a missing, valid and invalid `outpace.toml`: missing starts
   normally, valid values apply unless overridden by `.env`, and an invalid
   file stops startup with a key/line error. Confirm `outpace config show`
   reports the expected source layer and `outpace config check --config ...`
   matches the startup path.
5. Exercise a live-only property through `GET/PATCH /properties` and confirm
   `POST /properties/save` writes to the resolved config path; confirm
   explicit `.env` values still win after a restart.
6. With `VPN_PORT_FORWARDING=on`, confirm the engine binds the announced port
   and no static port; rotate `data/gluetun/forwarded_port` or the control API
   response and confirm the supervisor respawns outpace on the new port.
7. With `VPN_PORT_FORWARDING=static`, confirm the wrapper publishes the fixed
   port and firewall allowance, Gluetun starts in no-port mode, and the engine
   binds the static port without querying `/v1/portforward`.
8. With `VPN_PORT_FORWARDING=off`, confirm the engine starts after the VPN
   reports running, logs inbound disabled, and exposes no P2P inbound listener.
9. Confirm a stale port file cannot start the engine before the control API is
   reached in the current container run.
10. Confirm the read-only routes (`/engine`, `/events`, `/streams` details,
    `/broadcasts`, `/support`) answer without starting a stream.
11. Confirm `outpace config show --no-config` reports
    `tvbus.enabled = false  # default` (the stock image is not configured for
    TVBus) and that `OUTPACE_ENABLE_TVBUS=1` shows the env layer; the smoke
    test checks both.
12. arm64: repeat on real hardware when available (QEMU is only a compatibility
    smoke test, not a performance test).
13. armv7: start the image under QEMU and check `/healthz`; do not draw
    throughput conclusions from emulation.
14. Check `docker stats` and the `/streams` counters with several concurrent
    streams, especially on ARM.

## Licence

outpace is **AGPL-3.0-or-later**. The image redistributes its unmodified
binary; the licence and source reference are included in the image and in
[NOTICE](../../NOTICE). miniace-Outpace's own scripts remain
AGPL-3.0-or-later.
