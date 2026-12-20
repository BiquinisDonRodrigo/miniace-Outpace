#!/bin/sh
# Publish the configured port-forwarding mode to the shared volume before
# handing control to the official Gluetun entrypoint. The engine container
# reads only this boolean; the VPN credentials in gluetun.env never reach it.
set -eu

STATE_DIR=/tmp/gluetun
mkdir -p "$STATE_DIR"

case "${VPN_PORT_FORWARDING:-off}" in
  on) mode=on ;;
  off) mode=off ;;
  *) mode=invalid ;;
esac

tmp="$STATE_DIR/.port_forwarding.$$"
printf '%s\n' "$mode" > "$tmp"
mv "$tmp" "$STATE_DIR/port_forwarding"

exec /gluetun-entrypoint
