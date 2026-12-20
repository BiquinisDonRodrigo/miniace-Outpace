#!/bin/sh
# Publish the configured port-forwarding mode to the shared volume before
# handing control to the official Gluetun entrypoint. The engine container
# reads only the mode and, in static mode, the fixed port; the VPN credentials
# in gluetun.env never reach it.
#
# Modes:
#   on     native Gluetun port forwarding (Gluetun announces/rotates the port)
#   off    no inbound P2P listener (outbound-only engine)
#   static fixed port assigned by the provider (for example AirVPN), supplied
#          through VPN_PORT_FORWARDING_STATIC_PORT. Gluetun itself is started
#          with VPN_PORT_FORWARDING=off and the port is added to
#          FIREWALL_VPN_INPUT_PORTS automatically.
set -eu

STATE_DIR=/tmp/gluetun
MODE_FILE="$STATE_DIR/port_forwarding"
STATIC_PORT_FILE="$STATE_DIR/static_port"
mkdir -p "$STATE_DIR"

write_atomic() {
  file=$1
  content=$2
  tmp="$file.$$"
  printf '%s\n' "$content" > "$tmp"
  mv "$tmp" "$file"
}

fail_config() {
  echo "gluetun wrapper: ERROR: $1" >&2
  write_atomic "$MODE_FILE" invalid
  rm -f "$STATIC_PORT_FILE"
  exit 1
}

port_mode=${VPN_PORT_FORWARDING:-off}
case "$port_mode" in
  on|off)
    write_atomic "$MODE_FILE" "$port_mode"
    rm -f "$STATIC_PORT_FILE"
    ;;
  static)
    port=${VPN_PORT_FORWARDING_STATIC_PORT:-}
    case "$port" in
      ''|*[!0-9]*|0*)
        fail_config "VPN_PORT_FORWARDING_STATIC_PORT must be a decimal port 1-65535, got '$port'"
        ;;
    esac
    if [ "${#port}" -gt 5 ] || [ "$port" -lt 1 ] || [ "$port" -gt 65535 ]; then
      fail_config "VPN_PORT_FORWARDING_STATIC_PORT must be a decimal port 1-65535, got '$port'"
    fi

    write_atomic "$MODE_FILE" static
    write_atomic "$STATIC_PORT_FILE" "$port"

    # Gluetun must not attempt its native port-forwarding provider code (which
    # does not support static manual providers such as AirVPN).
    export VPN_PORT_FORWARDING=off

    # Allow the fixed port on the VPN tunnel interface, preserving any existing
    # FIREWALL_VPN_INPUT_PORTS entries without duplicating the static port.
    existing=${FIREWALL_VPN_INPUT_PORTS:-}
    merged=""
    found=0
    old_ifs=$IFS
    IFS=,
    for item in $existing; do
      item=$(printf '%s' "$item" | tr -d '[:space:]')
      [ -n "$item" ] || continue
      [ "$item" = "$port" ] && found=1
      if [ -n "$merged" ]; then
        merged="$merged,$item"
      else
        merged=$item
      fi
    done
    IFS=$old_ifs
    if [ "$found" -eq 0 ]; then
      if [ -n "$merged" ]; then
        merged="$merged,$port"
      else
        merged=$port
      fi
    fi
    export FIREWALL_VPN_INPUT_PORTS="$merged"
    ;;
  *)
    fail_config "VPN_PORT_FORWARDING must be on, off or static, got '$port_mode'"
    ;;
esac

exec /gluetun-entrypoint
