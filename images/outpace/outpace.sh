# Shared outpace engine launch and Gluetun/VPN supervision.
#
# Sourced by entrypoint.sh and healthcheck.sh. This file must only define
# variables and functions: it has no side effects when sourced, so the caller
# decides what to run and in which order (engine_init -> start_engine & ->
# port_watch_loop &).
#
# The engine runs behind Gluetun's network namespace. The wrapper publishes
# one of three port-forwarding modes:
#   - on: Gluetun natively announces the port; the engine binds only that port
#     and is restarted when it rotates.
#   - static: the provider assigns a fixed port (for example AirVPN); the
#     wrapper publishes it and allows it on the tunnel firewall; the engine
#     binds that fixed port without asking Gluetun's port-forwarding API.
#   - off: the engine runs as an outbound-only participant with inbound
#     serving disabled; it never waits for a port that will not arrive.

STATE_DIR="${STATE_DIR:-/tmp/miniace-outpace}"
GLUETUN_P2P_PORT_FILE="$STATE_DIR/gluetun_p2p_port"
ACTIVE_P2P_PORT_FILE="$STATE_DIR/active_p2p_port"
GLUETUN_API_SEEN_FILE="$STATE_DIR/gluetun_api_seen"

# Gluetun HTTP control server (HTTP_CONTROL_SERVER_ADDRESS=:8001 in the
# gluetun service). GET /v1/portforward returns {"ports":[...],"port":N};
# port 0 means no forwarded port right now. GET /v1/vpn/status returns
# {"status":"running"} once the tunnel is up. Gluetun's wrapper entrypoint
# publishes the port-forwarding mode and, in static mode, the fixed port to
# the shared volume.
GLUETUN_CONTROL_BASE="${GLUETUN_CONTROL_BASE:-http://127.0.0.1:8001}"
GLUETUN_PORT_FILE="${GLUETUN_PORT_FILE:-/tmp/gluetun/forwarded_port}"
GLUETUN_PORT_FORWARDING_FILE="${GLUETUN_PORT_FORWARDING_FILE:-/tmp/gluetun/port_forwarding}"
GLUETUN_STATIC_PORT_FILE="${GLUETUN_STATIC_PORT_FILE:-/tmp/gluetun/static_port}"
PORT_WATCH_INTERVAL_S="${PORT_WATCH_INTERVAL_S:-10}"

OUTPACE_BIN="${OUTPACE_BIN:-/opt/miniace-outpace/outpace}"
OUTPACE_BIND="${OUTPACE_BIND:-0.0.0.0:6878}"
OUTPACE_DATA_DIR="${OUTPACE_DATA_DIR:-/acestream/outpace}"
OUTPACE_CACHE_TYPE="${OUTPACE_CACHE_TYPE:-memory}"
OUTPACE_CACHE_DIR="${OUTPACE_CACHE_DIR:-$OUTPACE_DATA_DIR/cache}"
# OUTPACE_CONFIG follows outpace's own contract: unset or empty selects a
# default path. The stack's default lives in the persistent data volume so a
# file edited there survives container recreation.
OUTPACE_CONFIG_PATH="${OUTPACE_CONFIG:-$OUTPACE_DATA_DIR/outpace.toml}"

# Check before spawning either background loop. Canonical decimal integers
# avoid Bash's octal interpretation and arithmetic expansion of user input.
validate_outpace_config() {
  local name value api_port
  for name in OUTPACE_DATA_DIR OUTPACE_CACHE_DIR OUTPACE_BIND; do
    value=${!name}
    if [[ -z "$value" ]]; then
      echo "engine: ERROR: $name must not be empty" >&2
      return 1
    fi
  done
  api_port=${OUTPACE_BIND##*:}
  if [[ ! "$api_port" =~ ^[1-9][0-9]{0,4}$ ]] || (( api_port > 65535 )); then
    echo "engine: ERROR: OUTPACE_BIND must end with a valid TCP port, got '$OUTPACE_BIND'" >&2
    return 1
  fi
  if [[ ! "$OUTPACE_CACHE_TYPE" =~ ^(memory|disk)$ ]]; then
    echo "engine: ERROR: OUTPACE_CACHE_TYPE must be memory or disk, got '$OUTPACE_CACHE_TYPE'" >&2
    return 1
  fi
  if [[ ! "$PORT_WATCH_INTERVAL_S" =~ ^[1-9][0-9]{0,8}$ ]]; then
    echo "engine: ERROR: PORT_WATCH_INTERVAL_S must be a positive decimal integer, got '$PORT_WATCH_INTERVAL_S'" >&2
    return 1
  fi
  if [[ ! -x "$OUTPACE_BIN" ]]; then
    echo "engine: ERROR: outpace binary not found or not executable at $OUTPACE_BIN" >&2
    return 1
  fi
}

is_valid_port() {
  [[ "$1" =~ ^[0-9]+$ ]] && (( "$1" >= 1 && "$1" <= 65535 ))
}

# Probe the outpace HTTP API through its own healthcheck command. This
# understands a wildcard OUTPACE_BIND (probed on loopback) and an explicit
# bind address.
outpace_alive() {
  "$OUTPACE_BIN" healthcheck --addr "$OUTPACE_BIND" --timeout 3 >/dev/null 2>&1
}

# Echo Gluetun's VPN status ("running", "stopped", ...). A successful control
# API response also marks the API as seen in this container run, which unlocks
# the status-file fallback while Gluetun is restarting.
query_gluetun_vpn_status() {
  local response status
  if response=$(curl -fsS --max-time 3 "$GLUETUN_CONTROL_BASE/v1/vpn/status" 2>/dev/null); then
    : > "$GLUETUN_API_SEEN_FILE" 2>/dev/null || true
    status=$(printf '%s' "$response" \
      | sed -nE 's/.*"status"[[:space:]]*:[[:space:]]*"([^"]+)".*/\1/p' | head -n1)
    printf '%s\n' "$status"
    return 0
  fi
  return 1
}

# Echo the port announced by Gluetun, or nothing.
# Resolution order:
#   1. Gluetun control API GET /v1/portforward ({"ports":[...],"port":N}).
#      When the API answers it is authoritative: a missing port ("port":0)
#      means "not available" and the status file is deliberately ignored,
#      so a stale file cannot resurrect a port Gluetun no longer holds.
#   2. Only after the API has answered at least once in this container run,
#      and only while the API is unreachable (Gluetun restarting), the status
#      file Gluetun rewrites on every port change is consulted. This prevents
#      a file left by a previous run from starting the engine with a stale port.
query_gluetun_port() {
  local response port fp
  if response=$(curl -fsS --max-time 3 "$GLUETUN_CONTROL_BASE/v1/portforward" 2>/dev/null); then
    : > "$GLUETUN_API_SEEN_FILE" 2>/dev/null || true
    port=$(printf '%s' "$response" \
      | sed -nE 's/.*"port"[[:space:]]*:[[:space:]]*([0-9]{1,5}).*/\1/p' | head -n1)
    if is_valid_port "$port"; then
      printf '%s\n' "$port" > "$GLUETUN_P2P_PORT_FILE" 2>/dev/null || true
      printf '%s\n' "$port"
    fi
    return 0
  fi
  if [[ -f "$GLUETUN_API_SEEN_FILE" && -s "$GLUETUN_PORT_FILE" ]]; then
    fp=$(<"$GLUETUN_PORT_FILE")
    if is_valid_port "$fp"; then
      printf '%s\n' "$fp" > "$GLUETUN_P2P_PORT_FILE" 2>/dev/null || true
      printf '%s\n' "$fp"
    fi
  fi
}

# Echo the static port published by the Gluetun wrapper, or nothing. Static
# providers assign a fixed port that Gluetun does not negotiate.
query_static_port() {
  local port
  [[ -r "$GLUETUN_STATIC_PORT_FILE" ]] || return 0
  port=$(tr -d '[:space:]' < "$GLUETUN_STATIC_PORT_FILE" 2>/dev/null) || return 0
  if is_valid_port "$port"; then
    printf '%s\n' "$port"
  fi
}

# Echo the current P2P port for an inbound-capable mode (on or static), or
# nothing when the port is not available. Used by the supervisor and watcher.
current_forwarded_port() {
  case "$1" in
    on) query_gluetun_port ;;
    static) query_static_port ;;
    *) return 0 ;;
  esac
}

# Echo the port-forwarding mode published by Gluetun (on, off or static).
# Fails while the file is missing or invalid. Callers read it only after the
# Gluetun control API answers, so the file belongs to the current Gluetun run.
read_port_forwarding_mode() {
  local mode
  [[ -r "$GLUETUN_PORT_FORWARDING_FILE" ]] || return 1
  mode=$(tr -d '[:space:]' < "$GLUETUN_PORT_FORWARDING_FILE" 2>/dev/null) || return 1
  case "$mode" in
    on|off|static) printf '%s\n' "$mode" ;;
    *) return 1 ;;
  esac
}

# True when PID still belongs to this supervisor's outpace binary. Read
# cmdline as a NUL-delimited array with Bash builtins to avoid spawning a
# helper per process. Errors are silenced: PIDs can vanish between the glob
# and the read.
cmdline_is_outpace() {
  local pid=$1
  local -a argv=()
  [[ -r "/proc/$pid/cmdline" ]] || return 1
  mapfile -d '' -t argv < "/proc/$pid/cmdline" 2>/dev/null || return 1
  # The real ELF binary appears as "<bin> serve ..."; a test double invoked
  # through a shebang appears as "<interpreter> <bin> serve ...".
  if (( ${#argv[@]} >= 2 )) &&
     [[ "${argv[0]}" == "$OUTPACE_BIN" && "${argv[1]}" == "serve" ]]; then
    return 0
  fi
  if (( ${#argv[@]} >= 3 )) &&
     [[ "${argv[1]}" == "$OUTPACE_BIN" && "${argv[2]}" == "serve" ]]; then
    return 0
  fi
  return 1
}

# PIDs of running outpace processes, found through /proc because the image
# ships no ps/pgrep.
outpace_pids() {
  local d pid
  for d in /proc/[0-9]*; do
    [[ -r "$d/cmdline" ]] || continue
    pid=${d#/proc/}
    if cmdline_is_outpace "$pid"; then
      printf '%s\n' "$pid"
    fi
  done
}

# Stop only the processes present when this call started. A concurrent
# supervisor respawn must not be mistaken for a surviving old process while
# waiting for shutdown.
stop_engine() {
  local pid i remaining
  local -a pids=()
  mapfile -t pids < <(outpace_pids)
  (( ${#pids[@]} )) || return 0
  for pid in "${pids[@]}"; do
    kill -TERM "$pid" 2>/dev/null || true
  done
  for (( i=0; i<10; i++ )); do
    remaining=0
    for pid in "${pids[@]}"; do
      if cmdline_is_outpace "$pid"; then
        remaining=1
        break
      fi
    done
    (( remaining )) || return 0
    sleep 1
  done
  for pid in "${pids[@]}"; do
    if cmdline_is_outpace "$pid"; then
      kill -KILL "$pid" 2>/dev/null || true
    fi
  done
}

# Best-effort cleanup of daemons left over from a previous run: they keep
# holding the P2P port and wedge fresh starts.
sweep_engine_leftovers() {
  local pid
  for pid in $(outpace_pids); do
    kill -TERM "$pid" 2>/dev/null || true
  done
  sleep 1
  for pid in $(outpace_pids); do
    kill -KILL "$pid" 2>/dev/null || true
  done
}

# Spawn outpace as the supervisor's background child. Startup settings come
# from the container environment (.env), the TOML config file at
# $OUTPACE_CONFIG_PATH and the integration overrides for what Gluetun owns:
#   - port-forwarding mode: bind the forwarded/static P2P port, otherwise
#     disable inbound serving so no unforwarded listener is exposed;
#   - port mapping: Gluetun owns NAT-PMP/UPnP, so outpace never maps ports.
start_outpace() {
  local mode=$1 p2p=${2:-}
  case "$mode" in
    on|static)
      OUTPACE_BIND="$OUTPACE_BIND" \
      OUTPACE_DATA_DIR="$OUTPACE_DATA_DIR" \
      OUTPACE_PEER_LISTEN="0.0.0.0:${p2p}" \
      OUTPACE_ENABLE_PORT_MAPPING=0 \
      "$OUTPACE_BIN" serve --config "$OUTPACE_CONFIG_PATH" 2>&1 &
      ;;
    *)
      OUTPACE_BIND="$OUTPACE_BIND" \
      OUTPACE_DATA_DIR="$OUTPACE_DATA_DIR" \
      OUTPACE_ENABLE_INBOUND=0 \
      OUTPACE_ENABLE_PORT_MAPPING=0 \
      "$OUTPACE_BIN" serve --config "$OUTPACE_CONFIG_PATH" 2>&1 &
      ;;
  esac
}

# Engine supervisor.
#
# The API probe is independent of the launcher PID: outpace can crash while
# the process table still shows the shell wrapper. The forwarded port is
# re-resolved on every spawn; port rotations respawn immediately, crashes
# back off (3 -> 60 s). The supervisor waits for Gluetun's control API and
# VPN readiness before starting the engine in either mode.
start_engine() {
  local backoff=3 running=0 active_key="" active_p2p="" pid ready deadline
  local mode p2p key status logged_mode="" latest
  sweep_engine_leftovers
  while true; do
    if outpace_alive; then
      running=1
      sleep 5
      continue
    fi

    if ! status=$(query_gluetun_vpn_status); then
      echo "engine: Gluetun control server ($GLUETUN_CONTROL_BASE) is not reachable yet; waiting" >&2
      sleep 5
      continue
    fi
    if ! mode=$(read_port_forwarding_mode); then
      echo "engine: Gluetun port-forwarding mode is not available yet; waiting" >&2
      sleep 5
      continue
    fi
    if [[ -z "$logged_mode" ]]; then
      echo "engine: Gluetun port-forwarding mode: $mode"
      logged_mode=$mode
    elif [[ "$logged_mode" != "$mode" ]]; then
      echo "engine: WARNING: Gluetun port-forwarding mode changed ($logged_mode -> $mode); recreate the acestream container to apply it" >&2
      logged_mode=$mode
    fi

    case "$mode" in
      off)
        if [[ "$status" != "running" ]]; then
          echo "engine: waiting for the Gluetun VPN to be ready before starting outpace" >&2
          sleep 5
          continue
        fi
        p2p=""
        key="off"
        ;;
      on)
        p2p=$(query_gluetun_port)
        if ! is_valid_port "$p2p"; then
          echo "engine: no Gluetun forwarded port available yet; waiting (the engine only binds the announced P2P port)" >&2
          sleep 5
          continue
        fi
        key="$p2p"
        ;;
      static)
        p2p=$(query_static_port)
        if ! is_valid_port "$p2p"; then
          echo "engine: no static forwarded port available yet; waiting (check VPN_PORT_FORWARDING_STATIC_PORT in gluetun.env)" >&2
          sleep 5
          continue
        fi
        if [[ "$status" != "running" ]]; then
          echo "engine: waiting for the Gluetun VPN to be ready before starting outpace" >&2
          sleep 5
          continue
        fi
        key="static:$p2p"
        ;;
    esac

    if (( running )) && [[ "$key" == "$active_key" ]]; then
      running=0
      stop_engine
      backoff=$(( backoff * 2 ))
      if (( backoff > 60 )); then backoff=60; fi
      echo "engine: outpace stopped responding; retrying in ${backoff}s..." >&2
      sleep "$backoff"
      continue
    fi
    running=0
    stop_engine
    active_key=$key
    active_p2p=$p2p
    if [[ "$mode" == on || "$mode" == static ]]; then
      printf '%s\n' "$p2p" > "$ACTIVE_P2P_PORT_FILE" 2>/dev/null || true
      if [[ "$mode" == static ]]; then
        echo "engine: starting outpace (HTTP API on $OUTPACE_BIND, P2P on static forwarded port $p2p)"
      else
        echo "engine: starting outpace (HTTP API on $OUTPACE_BIND, P2P on forwarded port $p2p)"
      fi
    else
      rm -f "$ACTIVE_P2P_PORT_FILE" 2>/dev/null || true
      echo "engine: starting outpace (HTTP API on $OUTPACE_BIND, inbound disabled: VPN port forwarding is off)"
    fi
    start_outpace "$mode" "$p2p"
    pid=$!
    ready=0
    deadline=$(( SECONDS + 60 ))
    while (( SECONDS < deadline )); do
      if outpace_alive; then
        ready=1
        break
      fi
      if ! kill -0 "$pid" 2>/dev/null && [[ -z "$(outpace_pids)" ]]; then
        break
      fi
      sleep 1
    done
    if (( ready )); then
      running=1
      backoff=3
      continue
    fi
    stop_engine
    wait "$pid" 2>/dev/null || true
    if [[ "$mode" == on || "$mode" == static ]]; then
      latest=$(current_forwarded_port "$mode")
      if is_valid_port "$latest" && [[ "$latest" != "$p2p" ]]; then
        echo "engine: forwarded port rotated underneath us ($p2p -> $latest); respawning immediately" >&2
        backoff=3
        continue
      fi
    fi
    backoff=$(( backoff * 2 ))
    if (( backoff > 60 )); then backoff=60; fi
    echo "engine: outpace failed to become ready; retrying in ${backoff}s..." >&2
    sleep "$backoff"
  done
}

# Port-forward watcher. In mode on, providers rotate the forwarded port on
# reconnect; in mode static the fixed port is re-read from the shared volume.
# When the port changes or disappears, stop the engine so the supervisor
# respawns it bound to the current port. Mode off never enters this path.
port_watch_loop() {
  local mode next_port active_port current_active
  while true; do
    sleep "$PORT_WATCH_INTERVAL_S"
    mode=$(read_port_forwarding_mode) || continue
    [[ "$mode" == on || "$mode" == static ]] || continue
    next_port=$(current_forwarded_port "$mode")
    active_port=""
    [[ -r "$ACTIVE_P2P_PORT_FILE" ]] && active_port=$(<"$ACTIVE_P2P_PORT_FILE")
    if [[ -n "$active_port" && "$next_port" != "$active_port" ]] && outpace_alive; then
      if [[ -z "$next_port" ]]; then
        if [[ "$mode" == static ]]; then
          echo "engine: static forwarded port is no longer available; stopping the engine until it is restored" >&2
        else
          echo "engine: Gluetun stopped announcing a forwarded port; stopping the engine until a new port is announced" >&2
        fi
      else
        echo "engine: forwarded port changed ($active_port -> $next_port); restarting engine to rebind" >&2
      fi
      stop_engine
      # The supervisor may already have respawned the engine on the new port;
      # only clear the record if it still refers to the port we just stopped.
      if [[ -r "$ACTIVE_P2P_PORT_FILE" ]]; then
        current_active=$(<"$ACTIVE_P2P_PORT_FILE")
        if [[ "$current_active" == "$active_port" ]]; then
          rm -f "$ACTIVE_P2P_PORT_FILE" 2>/dev/null || true
        fi
      fi
    fi
  done
}

engine_init() {
  validate_outpace_config || return 1
  mkdir -p "$STATE_DIR" "$OUTPACE_DATA_DIR" 2>/dev/null || true
  if [[ "$OUTPACE_CACHE_TYPE" == disk ]]; then
    mkdir -p "$OUTPACE_CACHE_DIR" 2>/dev/null || true
  fi
  # Start each container run with a clean view of Gluetun: stale status files
  # from a previous run must never start the engine or unlock the fallback.
  rm -f "$GLUETUN_API_SEEN_FILE" "$GLUETUN_P2P_PORT_FILE" "$ACTIVE_P2P_PORT_FILE" 2>/dev/null || true
  echo "engine: outpace data dir $OUTPACE_DATA_DIR (cache=$OUTPACE_CACHE_TYPE, config=$OUTPACE_CONFIG_PATH)"
  if ! curl -fsS --max-time 2 "$GLUETUN_CONTROL_BASE/v1/vpn/status" >/dev/null 2>&1; then
    echo "engine: WARNING: Gluetun control server ($GLUETUN_CONTROL_BASE) is not reachable yet; the engine will wait for the VPN" >&2
  fi
}
