# syntax=docker/dockerfile:1
# miniace-Outpace engine image: outpace + Gluetun port-forward supervision
# + IPNS/IPFS playlist sync and HTTP playlist server, in a single container.
#
# outpace is a from-scratch Rust implementation of the public AceStream live
# path (AGPL-3.0-or-later): https://github.com/outpace-stream/outpace-engine
# The static binary and its licence are copied from the official multi-arch
# image pinned below (1.5.1); the repository does not vendor engine blobs.
# See NOTICE and the legal section of README.md.
#
# Always pin a release tag by its multi-arch index digest. The upstream
# edge/sha-<commit> tags are amd64-only and break the arm64 and armv7 builds.
FROM ghcr.io/outpace-stream/outpace-engine@sha256:3f4fc60a8879f3901d6707113e2748c2ce0bb82a43a53b86fb229d94263b1361 AS outpace

FROM python:3.10-slim

ENV PYTHONUNBUFFERED=1 \
    PYTHONDONTWRITEBYTECODE=1 \
    API_PORT=6878 \
    OUTPACE_DATA_DIR=/acestream/outpace \
    GLUETUN_CONTROL_BASE=http://127.0.0.1:8001 \
    GLUETUN_PORT_FILE=/tmp/gluetun/forwarded_port \
    PORT_WATCH_INTERVAL_S=10

# The python base already ships ca-certificates; curl and ss are the only
# runtime additions.
RUN apt-get update && \
    apt-get install -y --no-install-recommends curl iproute2 && \
    rm -rf /var/lib/apt/lists/*

COPY --from=outpace /usr/local/bin/outpace /opt/miniace-outpace/outpace
COPY --from=outpace /usr/share/doc/outpace/LICENSE /usr/share/doc/outpace/LICENSE
COPY NOTICE /usr/share/doc/outpace/NOTICE

COPY entrypoint.sh outpace.sh sync.py /opt/miniace-outpace/
RUN chmod +x /opt/miniace-outpace/entrypoint.sh /opt/miniace-outpace/outpace.sh

# 6878: engine HTTP API. 8080: playlist HTTP server.
EXPOSE 6878 8080

# The playlist server is the always-on foreground process; the engine itself
# may legitimately be down while waiting for a forwarded VPN port.
HEALTHCHECK --interval=30s --timeout=5s --start-period=20s --retries=3 \
    CMD curl -fsS http://127.0.0.1:8080/ >/dev/null || exit 1

ENTRYPOINT ["/opt/miniace-outpace/entrypoint.sh"]
