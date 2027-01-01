#!/usr/bin/env bash
# Local/CI validation for miniace-Outpace.
#
# Runs shell syntax checks, validates the tracked Compose templates in an
# isolated temporary project (never touching working .env files) and executes
# the supervisor integration tests against a mock Gluetun control API.
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$REPO_ROOT"

echo "==> Checking shell syntax"
bash -n images/outpace/entrypoint.sh images/outpace/outpace.sh images/outpace/healthcheck.sh
sh -n gluetun/entrypoint.sh

echo "==> Validating Compose configuration from templates"
if docker compose version >/dev/null 2>&1; then
  tmp_dir="$(mktemp -d "${TMPDIR:-/tmp}/miniace-compose.XXXXXX")"
  trap 'rm -rf "$tmp_dir"' EXIT

  cp docker-compose.yml "$tmp_dir/"
  cp docker-compose.dash.yml "$tmp_dir/"
  cp .env.example "$tmp_dir/.env"
  cp gluetun.env.example "$tmp_dir/gluetun.env"
  cp -R gluetun "$tmp_dir/gluetun"
  cp -R images "$tmp_dir/images"
  cp -R config "$tmp_dir/config"

  docker compose \
    -f "$tmp_dir/docker-compose.yml" \
    --project-directory "$tmp_dir" \
    config --quiet

  docker compose \
    -f "$tmp_dir/docker-compose.yml" \
    -f "$tmp_dir/docker-compose.dash.yml" \
    --project-directory "$tmp_dir" \
    config --quiet
else
  echo "docker compose not available; skipping Compose template validation" >&2
fi

echo "==> Running supervisor integration tests"
python3 tests/integration/test_supervisor.py

echo "All integration checks passed."
