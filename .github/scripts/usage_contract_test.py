#!/usr/bin/env python3
"""Prüft, dass der Python-Export vom Swift-Shared-Decoder gelesen wird.

Die IDs dürfen sich ändern; geprüft werden nur Eindeutigkeit und Typ.
Synthetische Fälle: fehlende Fensterdauer (null) und leere Kontingentliste.
"""
from __future__ import annotations

import json
import subprocess
import sys
import tempfile
from pathlib import Path
from typing import Any, Dict, List, Optional


ROOT = Path(__file__).resolve().parents[2]
EXPORT = ROOT / "mobile-export" / "export_usage.py"
FIXTURES = ROOT / "mobile-export" / "fixtures"
SHARED = ROOT / "iOS" / "Shared"
DECODER_SRC = Path(__file__).resolve().parent / "decode_usage.swift"
SWIFT_SOURCES = [
    SHARED / "UsageModels.swift",
    SHARED / "UsageJSON.swift",
    DECODER_SRC,
]


def fail(message: str) -> None:
    print(message, file=sys.stderr)
    raise SystemExit(1)


def run(cmd: List[str], **kwargs: Any) -> subprocess.CompletedProcess:
    return subprocess.run(cmd, check=False, text=True, capture_output=True, **kwargs)


def compile_decoder(work: Path) -> Path:
    binary = work / "decode_usage"
    missing = [str(path) for path in SWIFT_SOURCES if not path.is_file()]
    if missing:
        fail("Swift-Quellen fehlen: " + ", ".join(missing))
    proc = run(
        ["xcrun", "swiftc", "-O", "-o", str(binary), *[str(path) for path in SWIFT_SOURCES]]
    )
    if proc.returncode != 0:
        sys.stderr.write(proc.stdout)
        sys.stderr.write(proc.stderr)
        fail("Swift-Shared ließ sich nicht kompilieren")
    return binary


def decode(binary: Path, path: Path) -> Dict[str, Any]:
    proc = run([str(binary), str(path)])
    if proc.returncode != 0:
        sys.stderr.write(proc.stdout)
        sys.stderr.write(proc.stderr)
        fail("Swift-Decoder hat %s abgelehnt" % path)
    try:
        summary = json.loads(proc.stdout)
    except json.JSONDecodeError:
        fail("Swift-Decoder lieferte kein JSON für %s" % path)
    if not isinstance(summary, dict) or summary.get("ok") is not True:
        fail("Swift-Decoder meldete keinen Erfolg für %s" % path)
    return summary


def assert_ids(summary: Dict[str, Any], expected_count: Optional[int] = None) -> None:
    ids = summary.get("ids")
    if not isinstance(ids, list):
        fail("Decoder-Zusammenfassung ohne ID-Liste")
    if expected_count is not None and summary.get("quotaCount") != expected_count:
        fail("erwartete %s Kontingente, Decoder sah %s" % (expected_count, summary.get("quotaCount")))
    if summary.get("quotaCount") != len(ids):
        fail("quotaCount und ID-Liste passen nicht zusammen")
    cleaned = []
    for item in ids:
        if not isinstance(item, str) or not item.strip():
            fail("Kontingent-ID fehlt oder ist leer")
        cleaned.append(item)
    if len(cleaned) != len(set(cleaned)):
        fail("Kontingent-IDs sind nicht eindeutig")


def export_cache(cache_dir: Path, out: Path) -> Dict[str, Any]:
    proc = run(
        [
            sys.executable,
            str(EXPORT),
            "--cache-dir",
            str(cache_dir),
            "--out",
            str(out),
            "--now",
            "1766570400",
        ]
    )
    if proc.returncode != 0:
        sys.stderr.write(proc.stdout)
        sys.stderr.write(proc.stderr)
        fail("Export aus %s ist fehlgeschlagen" % cache_dir)
    payload = json.loads(out.read_text(encoding="utf-8"))
    if payload.get("version") != 1:
        fail("Export hat nicht Version 1")
    if not isinstance(payload.get("quotas"), list):
        fail("Export enthält keine Kontingentliste")
    return payload


def write_json(path: Path, payload: Dict[str, Any]) -> None:
    path.write_text(json.dumps(payload, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")


def test_fixture_export(binary: Path, work: Path) -> None:
    out = work / "fixture-usage.json"
    payload = export_cache(FIXTURES, out)
    if not payload["quotas"]:
        fail("Fixture-Export ist unerwartet leer")
    summary = decode(binary, out)
    if summary.get("version") != 1:
        fail("Fixture-Export hat im Decoder nicht Version 1")
    assert_ids(summary, expected_count=len(payload["quotas"]))
    print("ok  Fixture-Export wird von Swift Shared gelesen")


def test_missing_duration(binary: Path, work: Path) -> None:
    cache = work / "missing-duration-cache"
    cache.mkdir()
    write_json(
        cache / "synthetic.json",
        {
            "enabled": True,
            "displayName": "Claude",
            "usageLimits": {
                "checkedAt": "2026-12-24T10:59:06.505Z",
                "windows": [
                    {
                        "kind": "session",
                        "label": "Session",
                        "usedPercent": 12.5,
                        "resetsAt": "2026-12-24T15:00:00.000Z",
                    },
                    {
                        "kind": "custom",
                        "label": "Custom",
                        "usedPercent": 3,
                    },
                ],
            },
        },
    )
    out = work / "missing-duration-usage.json"
    payload = export_cache(cache, out)
    summary = decode(binary, out)
    assert_ids(summary, expected_count=len(payload["quotas"]))
    exported_windows = [quota.get("windowMinutes") for quota in payload["quotas"]]
    decoded_windows = summary.get("windowMinutes")
    if not isinstance(decoded_windows, list) or len(decoded_windows) != len(exported_windows):
        fail("Fensterdauern aus Export und Decoder passen nicht zusammen")
    for exported, decoded in zip(exported_windows, decoded_windows):
        if exported is None:
            if decoded is not None:
                fail("Swift Shared muss windowMinutes null akzeptieren, sah %s" % decoded)
        elif decoded is None or float(decoded) != float(exported):
            fail("Fensterdauer %s wurde als %s dekodiert" % (exported, decoded))
    print("ok  Export mit fehlender Fensterdauer wird von Swift Shared gelesen")

    synthetic = work / "null-duration.json"
    write_json(
        synthetic,
        {
            "version": 1,
            "generatedAt": 1766570400,
            "quotas": [
                {
                    "id": "opaque-null-duration",
                    "provider": "Claude",
                    "label": "5H",
                    "usedPercent": 12.5,
                    "windowMinutes": None,
                    "resetsAt": None,
                    "checkedAt": 1766570340,
                }
            ],
        },
    )
    summary = decode(binary, synthetic)
    assert_ids(summary, expected_count=1)
    if summary.get("windowMinutes") != [None]:
        fail("synthetisches windowMinutes null wurde nicht übernommen")
    print("ok  synthetisches windowMinutes null wird dekodiert")


def test_empty_quotas(binary: Path, work: Path) -> None:
    cache = work / "empty-cache"
    cache.mkdir()
    out = work / "empty-usage.json"
    payload = export_cache(cache, out)
    if payload["quotas"] != []:
        fail("leerer Cache muss eine leere Kontingentliste exportieren")
    summary = decode(binary, out)
    assert_ids(summary, expected_count=0)
    print("ok  leerer Export wird von Swift Shared gelesen")

    synthetic = work / "empty-quotas.json"
    write_json(
        synthetic,
        {"version": 1, "generatedAt": 1766570400, "quotas": []},
    )
    summary = decode(binary, synthetic)
    assert_ids(summary, expected_count=0)
    print("ok  synthetische leere Kontingentliste wird dekodiert")


def main() -> int:
    if not EXPORT.is_file():
        fail("Exporter fehlt: %s" % EXPORT)
    with tempfile.TemporaryDirectory(prefix="usage-contract-") as tmp:
        work = Path(tmp)
        binary = compile_decoder(work)
        test_fixture_export(binary, work)
        test_missing_duration(binary, work)
        test_empty_quotas(binary, work)
    print("alle Vertragstests bestanden")
    return 0


if __name__ == "__main__":
    sys.exit(main())
