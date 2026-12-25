#!/usr/bin/env python3
"""Integration tests for images/outpace/outpace.sh.

A fake `outpace` executable records each `serve` launch (arguments and
selected environment). A local HTTP server mocks the two Gluetun control
endpoints. Real supervisor loops run in a subprocess, so mode resolution,
readiness probes, port rotation/loss/recovery and shutdown are exercised.
"""

from __future__ import annotations

import json
import os
import socket
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from collections import Counter
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parents[2]
OUTPACE_LIB = REPO_ROOT / "images" / "outpace" / "outpace.sh"
READY_TIMEOUT = 15


class GluetunState:
    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._vpn_status = "running"
        self._port = 0
        self._requests: Counter[str] = Counter()

    def set_status(self, value: str) -> None:
        with self._lock:
            self._vpn_status = value

    def set_port(self, value: int) -> None:
        with self._lock:
            self._port = value

    def snapshot(self) -> tuple[str, int]:
        with self._lock:
            return self._vpn_status, self._port

    def record(self, path: str) -> None:
        with self._lock:
            self._requests[path] += 1

    def request_count(self, path: str) -> int:
        with self._lock:
            return self._requests[path]


class MockGluetun:
    def __init__(self) -> None:
        self.state = GluetunState()
        state = self.state

        class Handler(BaseHTTPRequestHandler):
            def log_message(self, *args):  # noqa: D401 - silence request logs
                return

            def do_GET(self) -> None:  # noqa: N802 - BaseHTTPRequestHandler API
                state.record(self.path)
                status, port = state.snapshot()
                if self.path == "/v1/vpn/status":
                    payload = {"status": status}
                elif self.path == "/v1/portforward":
                    payload = {"ports": [port] if port else [], "port": port}
                else:
                    self.send_response(404)
                    self.end_headers()
                    return
                body = json.dumps(payload).encode()
                self.send_response(200)
                self.send_header("Content-Type", "application/json")
                self.send_header("Content-Length", str(len(body)))
                self.end_headers()
                self.wfile.write(body)

        self.server = ThreadingHTTPServer(("127.0.0.1", 0), Handler)
        self.base = f"http://127.0.0.1:{self.server.server_port}"
        self.thread = threading.Thread(target=self.server.serve_forever, daemon=True)
        self.thread.start()

    def close(self) -> None:
        self.server.shutdown()
        self.server.server_close()
        self.thread.join(timeout=5)


def free_closed_port() -> int:
    sock = socket.socket()
    sock.bind(("127.0.0.1", 0))
    port = sock.getsockname()[1]
    sock.close()
    return port


def wait_for(predicate, timeout: float, description: str) -> None:
    deadline = time.monotonic() + timeout
    while time.monotonic() < deadline:
        if predicate():
            return
        time.sleep(0.05)
    raise AssertionError(f"timed out after {timeout}s waiting for {description}")


def clean_environment() -> dict[str, str]:
    env = {
        key: value
        for key, value in os.environ.items()
        if not key.startswith(("OUTPACE_", "GLUETUN_", "FAKE_OUTPACE_", "STATE_DIR"))
    }
    env["PATH"] = os.environ.get("PATH", "/usr/bin:/bin")
    return env


class FakeOutpace:
    """Create a fake outpace executable in a temporary directory."""

    SCRIPT = r"""#!/usr/bin/env bash
set -u
ready="${FAKE_OUTPACE_READY:?}"
log="${FAKE_OUTPACE_LOG:?}"
envdir="${FAKE_OUTPACE_ENV_DIR:?}"

event() {
  printf '%s\n' "$*" >> "$log"
}

case "${1:-}" in
  --version)
    printf 'outpace 1.6.0\n'
    ;;
  config)
    exit 0
    ;;
  healthcheck)
    if [[ -e "$ready" && ! -e "${FAKE_OUTPACE_UNHEALTHY:-/nonexistent/unhealthy}" ]]; then
      exit 0
    fi
    exit 1
    ;;
  serve)
    shift
    printf 'start pid=%s args=%s\n' "$$" "$*" >> "$log"
    env > "$envdir/env.$$"
    : > "$ready"
    trap 'event "stop pid=$$"; rm -f "$ready"; exit 0' TERM INT
    while true; do
      sleep 0.2
    done
    ;;
  *)
    printf 'unexpected fake outpace call: %s\n' "$*" >&2
    exit 2
    ;;
esac
"""

    def __init__(self, root: Path) -> None:
        self.root = root
        self.bin = root / "bin" / "outpace"
        self.bin.parent.mkdir(parents=True, exist_ok=True)
        self.bin.write_text(self.SCRIPT)
        self.bin.chmod(0o755)
        self.ready = root / "outpace-ready"
        self.log = root / "outpace.log"
        self.env_dir = root / "outpace-env"
        self.env_dir.mkdir(parents=True, exist_ok=True)

    def starts(self) -> list[tuple[int, str]]:
        if not self.log.exists():
            return []
        entries: list[tuple[int, str]] = []
        for line in self.log.read_text().splitlines():
            if not line.startswith("start "):
                continue
            rest = line[len("start ") :]
            pid_field, args = rest.split(" args=", 1)
            entries.append((int(pid_field.split("=", 1)[1]), args))
        return entries

    def environment_for(self, pid: int) -> dict[str, str]:
        result: dict[str, str] = {}
        for line in (self.env_dir / f"env.{pid}").read_text().splitlines():
            if "=" in line:
                key, value = line.split("=", 1)
                result[key] = value
        return result


class Harness:
    def __init__(
        self,
        root: Path,
        gluetun_base: str,
        fake: FakeOutpace,
        extra_env: dict[str, str] | None = None,
    ) -> None:
        self.root = root
        self.data_dir = root / "data" / "outpace"
        self.state_dir = root / "state"
        self.gluetun_dir = root / "gluetun"
        self.gluetun_dir.mkdir(parents=True, exist_ok=True)

        self.mode_file = self.gluetun_dir / "port_forwarding"
        self.forwarded_port_file = self.gluetun_dir / "forwarded_port"
        self.static_port_file = self.gluetun_dir / "static_port"
        self.output = root / "harness.log"
        self.script = root / "harness.sh"
        self.script.write_text(
            f"""#!/usr/bin/env bash
set -uo pipefail
SUP=""
WATCH=""
cleanup() {{
  trap - TERM INT
  if [[ -n "$SUP" ]]; then kill -TERM "$SUP" 2>/dev/null || true; fi
  if [[ -n "$WATCH" ]]; then kill -TERM "$WATCH" 2>/dev/null || true; fi
  if [[ -n "$SUP" ]]; then wait "$SUP" 2>/dev/null || true; fi
  if [[ -n "$WATCH" ]]; then wait "$WATCH" 2>/dev/null || true; fi
  stop_engine || true
  exit 0
}}
trap cleanup TERM INT
source "{OUTPACE_LIB}"
engine_init
start_engine &
SUP=$!
port_watch_loop &
WATCH=$!
wait
"""
        )
        self.script.chmod(0o755)

        env = clean_environment()
        env.update(
            {
                "STATE_DIR": str(self.state_dir),
                "GLUETUN_CONTROL_BASE": gluetun_base,
                "GLUETUN_PORT_FILE": str(self.forwarded_port_file),
                "GLUETUN_PORT_FORWARDING_FILE": str(self.mode_file),
                "GLUETUN_STATIC_PORT_FILE": str(self.static_port_file),
                "PORT_WATCH_INTERVAL_S": "1",
                "OUTPACE_BIN": str(fake.bin),
                "OUTPACE_BIND": "127.0.0.1:6878",
                "OUTPACE_DATA_DIR": str(self.data_dir),
                "OUTPACE_CACHE_TYPE": "memory",
                "OUTPACE_ENABLE_INBOUND": "1",
                "FAKE_OUTPACE_READY": str(fake.ready),
                "FAKE_OUTPACE_LOG": str(fake.log),
                "FAKE_OUTPACE_ENV_DIR": str(fake.env_dir),
            }
        )
        if extra_env:
            env.update(extra_env)
        self.env = env
        self.proc: subprocess.Popen[bytes] | None = None
        self._output_handle = None
        self.fake = fake

    def write_mode(self, mode: str) -> None:
        self.mode_file.write_text(f"{mode}\n")

    def write_forwarded_port(self, port: int) -> None:
        self.forwarded_port_file.write_text(f"{port}\n" if port else "")

    def write_static_port(self, port: int) -> None:
        self.static_port_file.write_text(f"{port}\n" if port else "")

    def start(self) -> None:
        self._output_handle = self.output.open("wb")
        self.proc = subprocess.Popen(
            ["bash", str(self.script)],
            cwd=REPO_ROOT,
            env=self.env,
            stdout=self._output_handle,
            stderr=subprocess.STDOUT,
        )

    def terminate_and_wait(self, timeout: float = READY_TIMEOUT) -> int:
        assert self.proc is not None
        if self.proc.poll() is None:
            self.proc.terminate()
        try:
            returncode = self.proc.wait(timeout=timeout)
        except subprocess.TimeoutExpired:
            self.proc.kill()
            returncode = self.proc.wait(timeout=5)
        if self._output_handle is not None:
            self._output_handle.close()
            self._output_handle = None
        return returncode

    def cleanup(self) -> None:
        if self.proc is not None and self.proc.poll() is None:
            self.terminate_and_wait()
        elif self._output_handle is not None:
            self._output_handle.close()
            self._output_handle = None

    def active_port(self) -> str:
        path = self.state_dir / "active_p2p_port"
        return path.read_text().strip() if path.exists() else ""


class SupervisorIntegrationTests(unittest.TestCase):
    def setUp(self) -> None:
        self.tmp = tempfile.TemporaryDirectory(prefix="miniace-supervisor-")
        self.root = Path(self.tmp.name)
        self.server = MockGluetun()
        self.fake = FakeOutpace(self.root)
        self.harness: Harness | None = None

    def tearDown(self) -> None:
        if self.harness is not None:
            self.harness.cleanup()
        self.server.close()
        self.tmp.cleanup()

    def create_harness(self, extra_env: dict[str, str] | None = None) -> Harness:
        self.harness = Harness(self.root, self.server.base, self.fake, extra_env)
        return self.harness

    def default_config_path(self, harness: Harness) -> str:
        return str(harness.data_dir / "outpace.toml")

    def started(self, harness: Harness, count: int, peer: str | None = None, config: str | None = None) -> bool:
        entries = harness.fake.starts()
        if len(entries) < count or not harness.fake.ready.exists():
            return False
        pid, args = entries[count - 1]
        try:
            env = harness.fake.environment_for(pid)
        except FileNotFoundError:
            return False
        if peer is not None and env.get("OUTPACE_PEER_LISTEN") != peer:
            return False
        if config is not None and f"--config {config}" not in args:
            return False
        return True

    def test_on_mode_rotation_loss_recovery_and_shutdown(self) -> None:
        state = self.server.state
        state.set_status("running")
        state.set_port(21000)
        h = self.create_harness()
        h.write_mode("on")
        h.write_forwarded_port(21000)
        config = self.default_config_path(h)
        h.start()

        wait_for(
            lambda: self.started(h, 1, peer="0.0.0.0:21000", config=config),
            READY_TIMEOUT,
            "mode on initial start on port 21000",
        )
        first_pid, first_args = h.fake.starts()[0]
        first_env = h.fake.environment_for(first_pid)
        self.assertIn(f"--config {config}", first_args)
        self.assertEqual(first_env.get("OUTPACE_ENABLE_PORT_MAPPING"), "0")
        self.assertEqual(first_env.get("OUTPACE_BIND"), "127.0.0.1:6878")
        self.assertEqual(first_env.get("OUTPACE_DATA_DIR"), str(h.data_dir))
        self.assertEqual(h.active_port(), "21000")

        # Rotation: watcher stops the engine; supervisor respawns on new port.
        state.set_port(21001)
        h.write_forwarded_port(21001)
        wait_for(
            lambda: self.started(h, 2, peer="0.0.0.0:21001", config=config),
            READY_TIMEOUT,
            "respawn after forwarded port rotation",
        )
        self.assertEqual(h.active_port(), "21001")

        # Loss: watcher stops the engine; no stale port may be reused.
        state.set_port(0)
        h.write_forwarded_port(0)
        wait_for(lambda: h.active_port() == "", 8, "active port cleared after forwarded port loss")
        wait_for(lambda: not h.fake.ready.exists(), 4, "engine stop after forwarded port loss")

        # Recovery: next announced port starts a fresh engine.
        state.set_port(21002)
        h.write_forwarded_port(21002)
        wait_for(
            lambda: self.started(h, 3, peer="0.0.0.0:21002", config=config),
            READY_TIMEOUT,
            "respawn after forwarded port recovery",
        )
        self.assertEqual(len(h.fake.starts()), 3)
        self.assertEqual(h.active_port(), "21002")

        returncode = h.terminate_and_wait()
        self.assertEqual(returncode, 0)
        wait_for(lambda: not h.fake.ready.exists(), 3, "engine stop on container shutdown")

    def test_static_mode_change_disappearance_recovery(self) -> None:
        state = self.server.state
        state.set_status("running")
        state.set_port(0)
        h = self.create_harness()
        h.write_mode("static")
        h.write_static_port(22000)
        config = self.default_config_path(h)
        h.start()

        wait_for(
            lambda: self.started(h, 1, peer="0.0.0.0:22000", config=config),
            READY_TIMEOUT,
            "mode static initial start on port 22000",
        )
        self.assertEqual(state.request_count("/v1/portforward"), 0)
        self.assertEqual(h.active_port(), "22000")

        h.write_static_port(22001)
        wait_for(
            lambda: self.started(h, 2, peer="0.0.0.0:22001", config=config),
            READY_TIMEOUT,
            "respawn after static port change",
        )
        self.assertEqual(state.request_count("/v1/portforward"), 0)
        self.assertEqual(h.active_port(), "22001")

        h.static_port_file.unlink()
        wait_for(lambda: h.active_port() == "", 8, "active port cleared after static port disappears")
        wait_for(lambda: not h.fake.ready.exists(), 4, "engine stop after static port disappears")

        h.write_static_port(22002)
        wait_for(
            lambda: self.started(h, 3, peer="0.0.0.0:22002", config=config),
            READY_TIMEOUT,
            "respawn after static port recovery",
        )
        self.assertEqual(len(h.fake.starts()), 3)
        self.assertEqual(state.request_count("/v1/portforward"), 0)
        self.assertEqual(h.active_port(), "22002")

    def test_off_mode_waits_for_vpn_and_forces_inbound_off(self) -> None:
        state = self.server.state
        state.set_status("stopped")
        state.set_port(0)
        h = self.create_harness()
        h.write_mode("off")
        config = self.default_config_path(h)
        h.start()

        time.sleep(1)
        self.assertEqual(h.fake.starts(), [])

        state.set_status("running")
        wait_for(
            lambda: self.started(h, 1, config=config),
            READY_TIMEOUT,
            "mode off start once VPN is running",
        )
        pid, args = h.fake.starts()[0]
        env = h.fake.environment_for(pid)
        self.assertIn(f"--config {config}", args)
        self.assertEqual(env.get("OUTPACE_ENABLE_INBOUND"), "0")
        self.assertEqual(env.get("OUTPACE_ENABLE_PORT_MAPPING"), "0")
        self.assertNotIn("OUTPACE_PEER_LISTEN", env)
        self.assertFalse((h.state_dir / "active_p2p_port").exists())

        returncode = h.terminate_and_wait()
        self.assertEqual(returncode, 0)
        wait_for(lambda: not h.fake.ready.exists(), 3, "engine stop on shutdown")

    def test_explicit_outpace_config_path_is_passed_to_serve(self) -> None:
        state = self.server.state
        state.set_status("running")
        state.set_port(23000)
        custom = str(self.root / "custom" / "outpace.toml")
        h = self.create_harness({"OUTPACE_CONFIG": custom})
        h.write_mode("on")
        h.write_forwarded_port(23000)
        h.start()

        wait_for(
            lambda: self.started(h, 1, peer="0.0.0.0:23000", config=custom),
            READY_TIMEOUT,
            "start with explicit OUTPACE_CONFIG path",
        )
        self.assertEqual(h.active_port(), "23000")

    def test_config_path_resolution_and_stale_port_rules(self) -> None:
        base_env = clean_environment()
        base_env["OUTPACE_DATA_DIR"] = "/custom/data"

        def resolve(extra: dict[str, str]) -> str:
            env = dict(base_env)
            env.update(extra)
            env["OUTPACE_LIB"] = str(OUTPACE_LIB)
            result = subprocess.run(
                ["bash", "-c", 'source "$OUTPACE_LIB"; printf "%s" "$OUTPACE_CONFIG_PATH"'],
                env=env,
                check=True,
                capture_output=True,
                text=True,
            )
            return result.stdout

        self.assertEqual(resolve({}), "/custom/data/outpace.toml")
        self.assertEqual(resolve({"OUTPACE_CONFIG": ""}), "/custom/data/outpace.toml")
        self.assertEqual(resolve({"OUTPACE_CONFIG": "/x/outpace.toml"}), "/x/outpace.toml")

        # API authoritative missing port ignores a stale forwarded_port file.
        state = self.server.state
        state.set_status("running")
        state.set_port(0)
        h = self.create_harness()
        h.forwarded_port_file.write_text("29999\n")
        env = dict(h.env)
        env["OUTPACE_LIB"] = str(OUTPACE_LIB)
        script = (
            'source "$OUTPACE_LIB"\n'
            'mkdir -p "$STATE_DIR"\n'
            'printf "online=%s\\n" "$(query_gluetun_port)"\n'
        )
        online = subprocess.run(
            ["bash", "-c", script],
            env=env,
            check=True,
            capture_output=True,
            text=True,
        )
        self.assertEqual(online.stdout.strip(), "online=")

        # Unreachable API before it has ever answered in this run: ignore file.
        closed = free_closed_port()
        stale_env = dict(env)
        stale_env["GLUETUN_CONTROL_BASE"] = f"http://127.0.0.1:{closed}"
        stale_dir = self.root / "stale-state"
        stale_env["STATE_DIR"] = str(stale_dir)
        unreachable = subprocess.run(
            ["bash", "-c", script],
            env=stale_env,
            check=True,
            capture_output=True,
            text=True,
        )
        self.assertEqual(unreachable.stdout.strip(), "online=")

        # Only after the API answered in this run may the file be used as a
        # fallback while the API is unreachable.
        stale_dir.mkdir(parents=True, exist_ok=True)
        (stale_dir / "gluetun_api_seen").touch()
        fallback = subprocess.run(
            ["bash", "-c", script],
            env=stale_env,
            check=True,
            capture_output=True,
            text=True,
        )
        self.assertEqual(fallback.stdout.strip(), "online=29999")


if __name__ == "__main__":
    unittest.main(verbosity=2)
