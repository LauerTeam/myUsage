#!/usr/bin/env python3
from __future__ import annotations

import json
import socket
import subprocess
import sys
import tempfile
import threading
import time
import unittest
import urllib.error
import urllib.request
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

import serve_usage  # noqa: E402

SERVE = ROOT / "serve_usage.py"


def free_port() -> int:
    sock = socket.socket()
    sock.bind(("127.0.0.1", 0))
    port = sock.getsockname()[1]
    sock.close()
    return port


class ServeTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.file = Path(self.tmp.name) / "usage.json"
        self.file.write_text('{"version":1,"generatedAt":1,"quotas":[]}\n', encoding="utf-8")
        self.port = free_port()
        self.proc = subprocess.Popen(
            [
                sys.executable,
                str(SERVE),
                "--file",
                str(self.file),
                "--host",
                "127.0.0.1",
                "--port",
                str(self.port),
            ],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        deadline = time.time() + 3
        last_error = None
        while time.time() < deadline:
            try:
                urllib.request.urlopen("http://127.0.0.1:%d/usage.json" % self.port, timeout=0.2)
                return
            except Exception as exc:  # noqa: BLE001
                last_error = exc
                time.sleep(0.05)
        self.proc.kill()
        raise RuntimeError("server did not start: %s" % last_error)

    def tearDown(self):
        self.proc.terminate()
        try:
            self.proc.wait(timeout=2)
        except subprocess.TimeoutExpired:
            self.proc.kill()
        self.tmp.cleanup()

    def fetch(self, path: str, method: str = "GET"):
        req = urllib.request.Request("http://127.0.0.1:%d%s" % (self.port, path), method=method)
        return urllib.request.urlopen(req, timeout=2)

    def test_serves_only_usage_json(self):
        with self.fetch("/usage.json") as resp:
            self.assertEqual(resp.status, 200)
            self.assertIn("application/json", resp.headers.get("Content-Type", ""))
            body = json.loads(resp.read().decode("utf-8"))
            self.assertEqual(body["version"], 1)

    def test_head_allowed(self):
        with self.fetch("/usage.json", method="HEAD") as resp:
            self.assertEqual(resp.status, 200)
            self.assertEqual(resp.read(), b"")

    def test_other_paths_are_404(self):
        for path in ("/", "/index.html", "/usage.json.bak", "/../usage.json", "/logs"):
            with self.assertRaises(urllib.error.HTTPError) as ctx:
                self.fetch(path)
            self.assertEqual(ctx.exception.code, 404)

    def test_post_rejected(self):
        with self.assertRaises(urllib.error.HTTPError) as ctx:
            self.fetch("/usage.json", method="POST")
        self.assertEqual(ctx.exception.code, 405)


class ServeBindTests(unittest.TestCase):
    def test_starts_without_reverse_dns(self):
        missing = Path(tempfile.gettempdir()) / "myusage-missing-usage.json"
        if missing.exists():
            missing.unlink()
        serve_usage.UsageHandler.usage_file = missing

        def slow_fqdn(name=""):
            time.sleep(10)
            return name or "localhost"

        started = time.time()
        with patch("socket.getfqdn", side_effect=slow_fqdn):
            server = serve_usage.LocalThreadingHTTPServer(("127.0.0.1", 0), serve_usage.UsageHandler)
        elapsed = time.time() - started
        self.assertLess(elapsed, 1.0)
        thread = threading.Thread(target=server.serve_forever, daemon=True)
        thread.start()
        try:
            port = server.server_address[1]
            with self.assertRaises(urllib.error.HTTPError) as ctx:
                urllib.request.urlopen("http://127.0.0.1:%d/usage.json" % port, timeout=1)
            self.assertEqual(ctx.exception.code, 503)
        finally:
            server.shutdown()
            server.server_close()
            thread.join(timeout=2)

    def test_refuses_non_localhost(self):
        rc = subprocess.call(
            [sys.executable, str(SERVE), "--host", "0.0.0.0", "--port", "17831"],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        self.assertEqual(rc, 2)


if __name__ == "__main__":
    unittest.main()
