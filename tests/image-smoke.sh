#!/usr/bin/env bash
# Smoke-test the built engine image (linux/amd64 by default).
#
# Usage: tests/image-smoke.sh [image]
set -euo pipefail

IMAGE="${1:-miniace-outpace:ci}"
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
tmp_dir="$(mktemp -d "${TMPDIR:-/tmp}/miniace-image-smoke.XXXXXX")"
trap 'rm -rf "$tmp_dir"' EXIT

in_image() {
  docker run --rm --entrypoint sh "$IMAGE" -c "$1"
}

echo "==> Checking outpace version"
version="$(in_image 'outpace --version')"
if [[ "$version" != "outpace 1.8.0" ]]; then
  echo "unexpected outpace version: $version" >&2
  exit 1
fi

echo "==> Checking required runtime and diagnostic commands"
for command in \
  outpace curl ip ss netstat ifconfig bmon nload iftop iperf3 mtr ping \
  tcpdump dig nslookup jq bash; do
  in_image "command -v $command >/dev/null"
done

echo "==> Checking TOML config validation and precedence"
cat > "$tmp_dir/outpace.toml" <<'EOF'
[stream]
session_buffer = 512
skip_repeats = false

[stream.hls]
window_segments = 10

[compat]
ts_startup_timeout_ms = 10000

[http]
media_cors_origins = ["https://player.example"]
EOF
cat > "$tmp_dir/bad.toml" <<'EOF'
[unknown]
key = true
EOF

docker run --rm -v "$tmp_dir:/data:ro" --entrypoint sh "$IMAGE" -c '
  outpace config check --config /data/outpace.toml
  outpace config show --config /data/outpace.toml >/tmp/effective.txt
  grep -F "stream.session_buffer = 512  # file" /tmp/effective.txt
  grep -F "stream.hls.window_segments = 10  # file" /tmp/effective.txt
  grep -F "compat.ts_startup_timeout_ms = 10000  # file" /tmp/effective.txt
  grep -F "stream.skip_repeats = false  # file" /tmp/effective.txt
'

docker run --rm -v "$tmp_dir:/data:ro" -e OUTPACE_SESSION_BUFFER=256 \
  --entrypoint sh "$IMAGE" -c '
  outpace config show --config /data/outpace.toml \
    | grep -F "stream.session_buffer = 256  # env:OUTPACE_SESSION_BUFFER"
'

if docker run --rm -v "$tmp_dir:/data:ro" --entrypoint sh "$IMAGE" \
  -c 'outpace config check --config /data/bad.toml' >/dev/null 2>&1; then
  echo "expected invalid TOML to fail config check" >&2
  exit 1
fi

if docker run --rm -e OUTPACE_SESSION_BUFFER=2000000 --entrypoint sh "$IMAGE" \
  -c 'outpace config check --no-config' >/dev/null 2>&1; then
  echo "expected OUTPACE_SESSION_BUFFER above 1048576 to fail" >&2
  exit 1
fi

echo "==> Checking the TVBus provider stays off by default"
docker run --rm --entrypoint sh "$IMAGE" -c '
  outpace config show --no-config | grep -F "tvbus.enabled = false  # default"
'
docker run --rm -e OUTPACE_ENABLE_TVBUS=1 --entrypoint sh "$IMAGE" -c '
  outpace config show --no-config | grep -F "tvbus.enabled = true  # env:OUTPACE_ENABLE_TVBUS"
'

echo "==> Checking supervisor configuration scripts"
docker run --rm --entrypoint bash "$IMAGE" -c '
  source /opt/miniace-outpace/outpace.sh
  test "$OUTPACE_CONFIG_PATH" = "${OUTPACE_DATA_DIR:-/acestream/outpace}/outpace.toml" \
    || test -n "${OUTPACE_CONFIG:-}"
  validate_outpace_config
'

echo "Image smoke tests passed."
