#!/usr/bin/env python3
from __future__ import annotations

import json
import re
import stat
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

import export_usage  # noqa: E402

FIXTURES = ROOT / "fixtures"
OPAQUE_ID = re.compile(r"^q[0-9a-f]{20,}$")
SECRET_MARKERS = (
    "secret-user@example.com",
    "hidden@example.com",
    "attacker@example.com",
    "tok_should_never_export",
    "tok_live_secret",
    "Claude Max Subscription",
    "accessToken",
    "resetCredits",
    "availableCount",
    "claudeAgent",
    "five_hour",
    "seven_day",
    "apiPercentUsed",
)


def quota_named(payload, provider, label):
    matches = [q for q in payload["quotas"] if q["provider"] == provider and q["label"] == label]
    return matches


class ExportTests(unittest.TestCase):
    def payload(self):
        return export_usage.build_payload(FIXTURES, now=1_766_570_400)

    def test_contract_shape(self):
        payload = self.payload()
        self.assertEqual(payload["version"], 1)
        self.assertEqual(payload["generatedAt"], 1_766_570_400)
        self.assertIsInstance(payload["quotas"], list)
        self.assertGreater(len(payload["quotas"]), 0)
        required = {
            "id",
            "provider",
            "label",
            "usedPercent",
            "windowMinutes",
            "resetsAt",
            "checkedAt",
        }
        for quota in payload["quotas"]:
            self.assertEqual(set(quota), required)
            self.assertRegex(quota["id"], OPAQUE_ID)
            self.assertIn(quota["provider"], export_usage.ALLOWED_PROVIDERS)
            self.assertTrue(
                quota["label"] in export_usage.ALLOWED_LABELS
                or (quota["label"][:-1].isdigit() and quota["label"][-1:] in {"H", "D"})
            )
            self.assertIsInstance(quota["usedPercent"], float)
            self.assertTrue(
                quota["windowMinutes"] is None
                or (isinstance(quota["windowMinutes"], int) and quota["windowMinutes"] > 0)
            )
            self.assertTrue(quota["resetsAt"] is None or isinstance(quota["resetsAt"], int))
            self.assertIsInstance(quota["checkedAt"], int)

    def test_mac_app_semantics(self):
        payload = self.payload()
        claude = quota_named(payload, "Claude", "5H")
        self.assertTrue(any(q["usedPercent"] == 12.5 and q["windowMinutes"] == 300 for q in claude))
        weekly = [q for q in payload["quotas"] if q["provider"] == "Claude" and q["label"] == "7D"]
        self.assertTrue(any(q["usedPercent"] == 9.0 for q in weekly))
        grok_om = quota_named(payload, "Grok", "OM")
        self.assertEqual(len(grok_om), 1)
        self.assertEqual(quota_named(payload, "Grok", "CM")[0]["label"], "CM")
        self.assertIsNone(quota_named(payload, "Grok", "CM")[0]["resetsAt"])
        self.assertEqual(quota_named(payload, "Grok", "30D")[0]["windowMinutes"], 43200)
        self.assertTrue(any(q["provider"] == "Codex" and q["label"] == "5H" for q in payload["quotas"]))
        self.assertTrue(any(q["provider"] == "AG" and q["label"] == "7D" for q in payload["quotas"]))
        unknown_duration = [q for q in payload["quotas"] if q["provider"] == "Claude" and q["usedPercent"] == 8.0]
        self.assertEqual(len(unknown_duration), 1)
        self.assertIsNone(unknown_duration[0]["windowMinutes"])
        self.assertEqual(unknown_duration[0]["label"], "5H")

    def test_stable_opaque_ids(self):
        first = [q["id"] for q in self.payload()["quotas"]]
        second = [q["id"] for q in self.payload()["quotas"]]
        self.assertEqual(first, second)
        expected = export_usage.opaque_quota_id("claudeAgent", "five_hour")
        self.assertIn(expected, first)
        dumped = json.dumps(self.payload())
        self.assertNotIn("claudeAgent", dumped)
        self.assertNotIn("five_hour", dumped)
        self.assertNotIn("email-leak", dumped)

    def test_skips_disabled_empty_and_missing_checked_at(self):
        payload = self.payload()
        percents = {q["usedPercent"] for q in payload["quotas"]}
        self.assertNotIn(50.0, percents)
        self.assertFalse(any(q["provider"] == "Other" and q["usedPercent"] == 3.0 for q in payload["quotas"]))

    def test_unique_ids(self):
        ids = [q["id"] for q in self.payload()["quotas"]]
        self.assertEqual(len(ids), len(set(ids)))

    def test_allowlist_and_no_secrets(self):
        payload = self.payload()
        text = json.dumps(payload)
        for marker in SECRET_MARKERS:
            self.assertNotIn(marker, text)
        self.assertNotIn("@", text)
        leak = [q for q in payload["quotas"] if q["usedPercent"] == 33.0]
        self.assertEqual(len(leak), 1)
        self.assertEqual(leak[0]["provider"], "Other")
        self.assertEqual(leak[0]["label"], "?")
        unknown = [q for q in payload["quotas"] if q["usedPercent"] == 4.0]
        self.assertEqual(unknown[0]["provider"], "Other")

    def test_unknown_duration_keeps_window_as_null(self):
        with tempfile.TemporaryDirectory() as tmp:
            cache = Path(tmp)
            (cache / "custom.json").write_text(
                json.dumps(
                    {
                        "enabled": True,
                        "displayName": "Anthropic (Abo)",
                        "usageLimits": {
                            "checkedAt": "2026-12-24T10:00:00.000Z",
                            "windows": [
                                {
                                    "id": "burst",
                                    "kind": "custom",
                                    "label": "Session",
                                    "usedPercent": 17,
                                    "resetsAt": "2026-12-24T15:00:00.000Z",
                                }
                            ],
                        },
                    }
                ),
                encoding="utf-8",
            )
            payload = export_usage.build_payload(cache, now=1)
            self.assertEqual(len(payload["quotas"]), 1)
            self.assertIsNone(payload["quotas"][0]["windowMinutes"])
            self.assertEqual(payload["quotas"][0]["usedPercent"], 17.0)

    def test_filename_email_does_not_leak(self):
        with tempfile.TemporaryDirectory() as tmp:
            cache = Path(tmp)
            src = (FIXTURES / "email-leak.json").read_text(encoding="utf-8")
            (cache / "user@example.com.json").write_text(src, encoding="utf-8")
            payload = export_usage.build_payload(cache, now=1)
            dumped = json.dumps(payload)
            self.assertNotIn("user@example.com", dumped)
            self.assertNotIn("@", dumped)
            self.assertEqual(payload["quotas"][0]["provider"], "Other")
            self.assertRegex(payload["quotas"][0]["id"], OPAQUE_ID)

    def test_atomic_private_write(self):
        with tempfile.TemporaryDirectory() as tmp:
            out_dir = Path(tmp) / "private"
            out = out_dir / "usage.json"
            export_usage.atomic_write_json(out, self.payload())
            self.assertTrue(out.is_file())
            mode_dir = stat.S_IMODE(out_dir.stat().st_mode)
            mode_file = stat.S_IMODE(out.stat().st_mode)
            self.assertEqual(mode_dir, 0o700)
            self.assertEqual(mode_file, 0o600)
            loaded = json.loads(out.read_text(encoding="utf-8"))
            self.assertEqual(loaded["version"], 1)
            leftovers = [p.name for p in out_dir.iterdir() if p.name != "usage.json"]
            self.assertEqual(leftovers, [])

    def test_cli_writes_out_file(self):
        with tempfile.TemporaryDirectory() as tmp:
            out = Path(tmp) / "nested" / "usage.json"
            rc = export_usage.main(
                ["--cache-dir", str(FIXTURES), "--out", str(out), "--now", "1766570400"]
            )
            self.assertEqual(rc, 0)
            loaded = json.loads(out.read_text(encoding="utf-8"))
            self.assertEqual(loaded["generatedAt"], 1766570400)
            self.assertTrue(loaded["quotas"])


if __name__ == "__main__":
    unittest.main()
