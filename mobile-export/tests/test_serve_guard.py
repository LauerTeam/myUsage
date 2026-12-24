#!/usr/bin/env python3
from __future__ import annotations

import json
import os
import socket
import stat
import subprocess
import sys
import tempfile
import time
import unittest
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

import serve_guard  # noqa: E402

FIXTURES = Path(__file__).resolve().parent / "fixtures"
SERVE = ROOT / "serve_usage.py"
ENABLE = ROOT / "enable-serve.sh"
DISABLE = ROOT / "disable-serve.sh"


def load(name: str) -> str:
    return (FIXTURES / name).read_text(encoding="utf-8")


class ServeGuardTests(unittest.TestCase):
    def test_enable_when_free(self):
        result = serve_guard.inspect_enable(load("serve-empty.json"))
        self.assertEqual(result, {"ok": True, "action": "enable", "reason": "port_443_free"})

    def test_enable_already_own_route(self):
        result = serve_guard.inspect_enable(load("serve-own.json"))
        self.assertTrue(result["ok"])
        self.assertEqual(result["action"], "already")

    def test_refuse_occupied_root(self):
        result = serve_guard.inspect_enable(load("serve-occupied-root.json"))
        self.assertFalse(result["ok"])
        self.assertEqual(result["reason"], "port_443_occupied")

    def test_refuse_funnel(self):
        result = serve_guard.inspect_enable(load("serve-funnel.json"))
        self.assertFalse(result["ok"])
        self.assertEqual(result["reason"], "funnel_on_443")
        disable = serve_guard.inspect_disable(load("serve-funnel.json"))
        self.assertFalse(disable["ok"])

    def test_refuse_unknown_json(self):
        with self.assertRaises(serve_guard.ServeStateError):
            serve_guard.inspect_enable("not-json")
        with self.assertRaises(serve_guard.ServeStateError):
            serve_guard.inspect_enable("[]")
        with self.assertRaises(serve_guard.ServeStateError):
            serve_guard.inspect_enable("")

    def test_refuse_foreground_occupied(self):
        result = serve_guard.inspect_enable(load("serve-foreground-occupied.json"))
        self.assertFalse(result["ok"])

    def test_disable_only_own_route(self):
        own = serve_guard.inspect_disable(load("serve-own.json"))
        self.assertEqual(own["action"], "disable")
        absent = serve_guard.inspect_disable(load("serve-empty.json"))
        self.assertEqual(absent["action"], "already")
        foreign = serve_guard.inspect_disable(load("serve-foreign-usage.json"))
        self.assertFalse(foreign["ok"])
        self.assertEqual(foreign["reason"], "foreign_usage_route")
        occupied = serve_guard.inspect_disable(load("serve-occupied-root.json"))
        self.assertEqual(occupied["action"], "already")

    def _status_with_proxy(self, proxy: str) -> str:
        return json.dumps(
            {
                "TCP": {"443": {"HTTPS": True}},
                "Web": {
                    "macmini.tailnet.ts.net:443": {
                        "Handlers": {"/usage.json": {"Proxy": proxy}}
                    }
                },
            }
        )

    def test_disable_requires_exact_proxy_target(self):
        own = serve_guard.inspect_disable(self._status_with_proxy(serve_guard.OWN_TARGET))
        self.assertEqual(own["action"], "disable")
        foreign_targets = (
            "https://127.0.0.1:17831/usage.json?other=1",
            "https://127.0.0.1:17831/usage.json",
            "http://127.0.0.1:17831/usage.json?other=1",
            "http://127.0.0.1:17831/usage.json#frag",
            "http://localhost:17831/usage.json",
            "http://127.0.0.1:17831/usage.json/",
            "http://127.0.0.1:17831/other.json",
        )
        for target in foreign_targets:
            result = serve_guard.inspect_disable(self._status_with_proxy(target))
            self.assertFalse(result["ok"], target)
            self.assertEqual(result["action"], "refuse", target)
            self.assertEqual(result["reason"], "foreign_usage_route", target)
            enable = serve_guard.inspect_enable(self._status_with_proxy(target))
            self.assertFalse(enable["ok"], target)


class FakeTailscaleScripts(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.dir = Path(self.tmp.name)
        self.status = self.dir / "status.json"
        self.log = self.dir / "calls.log"
        self.status.write_text("{}\n", encoding="utf-8")
        fake = self.dir / "tailscale"
        fake.write_text(
            """#!/usr/bin/env python3
import json, os, sys
from pathlib import Path
status = Path(os.environ["FAKE_STATUS"])
log = Path(os.environ["FAKE_LOG"])
log.write_text(log.read_text() + " ".join(sys.argv[1:]) + "\\n" if log.exists() else " ".join(sys.argv[1:]) + "\\n")
args = sys.argv[1:]
if args[:3] == ["serve", "status", "--json"]:
    sys.stdout.write(status.read_text())
    raise SystemExit(0)
if args[:1] == ["serve"] and "--set-path=/usage.json" in args and args[-1] != "off":
    status.write_text(json.dumps({
        "TCP": {"443": {"HTTPS": True}},
        "Web": {"macmini.tailnet.ts.net:443": {"Handlers": {"/usage.json": {"Proxy": "http://127.0.0.1:17831/usage.json"}}}},
    }))
    raise SystemExit(0)
if args[:1] == ["serve"] and args[-1] == "off":
    status.write_text("{}\\n")
    raise SystemExit(0)
raise SystemExit(1)
""",
            encoding="utf-8",
        )
        fake.chmod(fake.stat().st_mode | stat.S_IEXEC)
        self.fake = fake
        self.usage = self.dir / "usage.json"
        self.usage.write_text('{"version":1,"generatedAt":1,"quotas":[]}\n', encoding="utf-8")
        self.port = self._free_port()
        self.proc = subprocess.Popen(
            [sys.executable, str(SERVE), "--file", str(self.usage), "--host", "127.0.0.1", "--port", str(self.port)],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        deadline = time.time() + 3
        while time.time() < deadline:
            try:
                urllib.request.urlopen("http://127.0.0.1:%d/usage.json" % self.port, timeout=0.2)
                break
            except Exception:
                time.sleep(0.05)
        else:
            self.proc.kill()
            raise RuntimeError("local serve helper did not start")

    def tearDown(self):
        self.proc.terminate()
        try:
            self.proc.wait(timeout=2)
        except subprocess.TimeoutExpired:
            self.proc.kill()
        self.tmp.cleanup()

    def _free_port(self) -> int:
        sock = socket.socket()
        sock.bind(("127.0.0.1", 0))
        port = sock.getsockname()[1]
        sock.close()
        return port

    def run_script(self, script: Path, status_text: str):
        self.status.write_text(status_text, encoding="utf-8")
        env = os.environ.copy()
        env["TAILSCALE"] = str(self.fake)
        env["FAKE_STATUS"] = str(self.status)
        env["FAKE_LOG"] = str(self.log)
        env["PYTHON"] = sys.executable
        # enable-serve talks to the real helper port 17831; start that too if needed
        return subprocess.run(
            ["/bin/zsh", str(script)],
            cwd=str(ROOT),
            env=env,
            capture_output=True,
            text=True,
        )

    def test_enable_refuses_occupied_without_changing(self):
        occupied = load("serve-occupied-root.json")
        # enable-serve requires localhost:17831; start dedicated helper if free
        helper = None
        try:
            urllib.request.urlopen("http://127.0.0.1:17831/usage.json", timeout=0.2)
        except Exception:
            helper = subprocess.Popen(
                [sys.executable, str(SERVE), "--file", str(self.usage), "--host", "127.0.0.1", "--port", "17831"],
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
            )
            time.sleep(0.2)
        try:
            result = self.run_script(ENABLE, occupied)
            self.assertNotEqual(result.returncode, 0)
            self.assertEqual(self.status.read_text(encoding="utf-8"), occupied)
            log = self.log.read_text(encoding="utf-8") if self.log.exists() else ""
            self.assertIn("serve status --json", log)
            self.assertNotIn("--bg", log)
        finally:
            if helper is not None:
                helper.terminate()
                helper.wait(timeout=2)

    def test_disable_refuses_foreign_route(self):
        foreign = load("serve-foreign-usage.json")
        result = self.run_script(DISABLE, foreign)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(json.loads(self.status.read_text(encoding="utf-8")), json.loads(foreign))
        log = self.log.read_text(encoding="utf-8") if self.log.exists() else ""
        self.assertNotIn(" off", log)

    def test_disable_refuses_https_query_proxy(self):
        foreign = json.dumps(
            {
                "TCP": {"443": {"HTTPS": True}},
                "Web": {
                    "macmini.tailnet.ts.net:443": {
                        "Handlers": {
                            "/usage.json": {
                                "Proxy": "https://127.0.0.1:17831/usage.json?other=1"
                            }
                        }
                    }
                },
            }
        )
        result = self.run_script(DISABLE, foreign)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(json.loads(self.status.read_text(encoding="utf-8")), json.loads(foreign))
        log = self.log.read_text(encoding="utf-8") if self.log.exists() else ""
        self.assertNotIn(" off", log)


class RenderPlistTests(unittest.TestCase):
    def test_special_characters_in_paths(self):
        with tempfile.TemporaryDirectory() as tmp:
            weird = Path(tmp) / 'App & Support <T3> "Export"'
            weird.mkdir()
            export_plist = Path(tmp) / "export.plist"
            serve_plist = Path(tmp) / "serve.plist"
            rc = subprocess.call(
                [
                    sys.executable,
                    str(ROOT / "render_plists.py"),
                    "--python",
                    "/usr/bin/python3",
                    "--export-py",
                    str(weird / "export_usage.py"),
                    "--serve-py",
                    str(weird / "serve_usage.py"),
                    "--cache-dir",
                    str(weird / "caches"),
                    "--out-file",
                    str(weird / "usage.json"),
                    "--out-dir",
                    str(weird),
                    "--log-dir",
                    str(weird / "logs"),
                    "--export-plist",
                    str(export_plist),
                    "--serve-plist",
                    str(serve_plist),
                ]
            )
            self.assertEqual(rc, 0)
            lint = subprocess.run(["plutil", "-lint", str(export_plist)], capture_output=True, text=True)
            self.assertEqual(lint.returncode, 0, lint.stderr)
            loaded = subprocess.check_output(["plutil", "-convert", "json", "-o", "-", str(export_plist)])
            data = json.loads(loaded)
            self.assertIn("&", data["WorkingDirectory"])
            self.assertIn("<T3>", data["ProgramArguments"][1])


if __name__ == "__main__":
    unittest.main()
