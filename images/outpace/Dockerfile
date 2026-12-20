# syntax=docker/dockerfile:1
# miniace-Outpace engine image: outpace + Gluetun/VPN port supervision.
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

FROM debian:bookworm-slim@sha256:8fc23199a66929a35c183c2592c022cd5a99f07fd512fc0e1b9cee4b7329fe2c

ENV OUTPACE_BIND=0.0.0.0:6878 \
    OUTPACE_DATA_DIR=/acestream/outpace \
    GLUETUN_CONTROL_BASE=http://127.0.0.1:8001 \
    GLUETUN_PORT_FILE=/tmp/gluetun/forwarded_port \
    GLUETUN_PORT_FORWARDING_FILE=/tmp/gluetun/port_forwarding \
    GLUETUN_STATIC_PORT_FILE=/tmp/gluetun/static_port \
    PORT_WATCH_INTERVAL_S=10

# bash and curl run the supervisor and talk to the Gluetun control API;
# iproute2 provides ss for diagnostics; bmon and net-tools provide bandwidth
# and interface diagnostics; ca-certificates covers HTTPS fetches.
RUN apt-get update && \
    apt-get install -y --no-install-recommends \
        bash ca-certificates curl iproute2 bmon net-tools && \
    rm -rf /var/lib/apt/lists/*

COPY --from=outpace /usr/local/bin/outpace /opt/miniace-outpace/outpace
COPY --from=outpace /usr/share/doc/outpace/LICENSE /usr/share/doc/outpace/LICENSE
COPY NOTICE /usr/share/doc/outpace/NOTICE

COPY entrypoint.sh outpace.sh healthcheck.sh /opt/miniace-outpace/
RUN chmod +x /opt/miniace-outpace/entrypoint.sh \
             /opt/miniace-outpace/outpace.sh \
             /opt/miniace-outpace/healthcheck.sh

# 6878: engine HTTP API. RTMP ingest stays on loopback by default.
EXPOSE 6878

# The engine answers /healthz once the supervisor has started it. While the
# VPN or a forwarded port is still pending, the container is reported as
# unhealthy; Docker keeps running it subject to restart policy.
HEALTHCHECK --interval=30s --timeout=5s --start-period=90s --retries=3 \
    CMD /opt/miniace-outpace/healthcheck.sh

ENTRYPOINT ["/opt/miniace-outpace/entrypoint.sh"]
