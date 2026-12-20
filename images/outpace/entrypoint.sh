#!/usr/bin/env bash
# miniace-Outpace engine container entrypoint.
#
# Shares Gluetun's network namespace (network_mode: service:gluetun):
#   - reads the port-forwarding mode published by Gluetun
#   - resolves the forwarded P2P port when port forwarding is enabled
#   - starts and supervises the outpace engine
set -uo pipefail

source /opt/miniace-outpace/outpace.sh

engine_init || exit 1

SUPERVISOR_PID=""
WATCHER_PID=""

shutdown() {
  trap - TERM INT
  echo "entrypoint: shutting down"
  if [[ -n "$SUPERVISOR_PID" ]]; then
    kill -TERM "$SUPERVISOR_PID" 2>/dev/null || true
  fi
  if [[ -n "$WATCHER_PID" ]]; then
    kill -TERM "$WATCHER_PID" 2>/dev/null || true
  fi
  wait "$SUPERVISOR_PID" 2>/dev/null || true
  wait "$WATCHER_PID" 2>/dev/null || true
  stop_engine || true
  exit 0
}
trap shutdown TERM INT

start_engine &
SUPERVISOR_PID=$!
port_watch_loop &
WATCHER_PID=$!

wait
