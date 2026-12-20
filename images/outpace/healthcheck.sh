#!/usr/bin/env bash
# Container healthcheck: ask outpace itself whether the configured HTTP API
# answers /healthz. The engine may legitimately be waiting for the VPN or for
# a forwarded port; in that case the container is reported as unhealthy until
# the supervisor starts the daemon.
set -uo pipefail

source /opt/miniace-outpace/outpace.sh

outpace_alive
