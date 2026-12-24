#!/usr/bin/env python3
"""Prüft den Export gegen den echten lokalen T3-Cache, ohne private Werte auszugeben."""
from __future__ import annotations

import json
import re
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))

import export_usage  # noqa: E402

CACHE = Path.home() / ".t3" / "caches"
REQUIRED = {"id", "provider", "label", "usedPercent", "windowMinutes", "resetsAt", "checkedAt"}
OPAQUE_ID = re.compile(r"^q[0-9a-f]{20,}$")
FORBIDDEN_SUBSTRINGS = (
    "accessToken",
    "refreshToken",
    "apiKey",
    "password",
    "authorization",
    "@",
    "email",
    "workspaceId",
    "resetCredits",
    "claudeAgent",
    "five_hour",
    "seven_day",
)


def inspect_cache() -> dict:
    files = sorted(CACHE.glob("*.json")) if CACHE.is_dir() else []
    summary = {
        "cache_exists": CACHE.is_dir(),
        "json_files": len(files),
        "enabled_with_windows": 0,
        "windows_total": 0,
        "checkedAt_parsed": 0,
        "checkedAt_missing_or_bad": 0,
        "skipped_disabled": 0,
        "skipped_no_windows": 0,
    }
    for path in files:
        try:
            obj = json.loads(path.read_text(encoding="utf-8"))
        except (OSError, json.JSONDecodeError):
            continue
        if not isinstance(obj, dict):
            continue
        if obj.get("enabled") is False:
            summary["skipped_disabled"] += 1
            continue
        usage = obj.get("usageLimits")
        windows = usage.get("windows") if isinstance(usage, dict) else None
        if not isinstance(windows, list) or not windows:
            summary["skipped_no_windows"] += 1
            continue
        summary["enabled_with_windows"] += 1
        summary["windows_total"] += len(windows)
        checked = export_usage.unix_seconds(usage.get("checkedAt") if isinstance(usage, dict) else None)
        if checked is None:
            summary["checkedAt_missing_or_bad"] += 1
        else:
            summary["checkedAt_parsed"] += 1
    return summary


def main() -> int:
    cache_summary = inspect_cache()
    payload = export_usage.build_payload(CACHE)
    ids = [q.get("id") for q in payload.get("quotas", [])]
    problems = []
    raw_names = [p.stem for p in CACHE.glob("*.json")] if CACHE.is_dir() else []

    if payload.get("version") != 1:
        problems.append("version")
    if not isinstance(payload.get("generatedAt"), int):
        problems.append("generatedAt")
    if not isinstance(payload.get("quotas"), list):
        problems.append("quotas")
    if len(ids) != len(set(ids)):
        problems.append("duplicate_ids")

    for quota in payload.get("quotas", []):
        if set(quota) != REQUIRED:
            problems.append("quota_keys")
            break
        if not isinstance(quota["id"], str) or not OPAQUE_ID.match(quota["id"]):
            problems.append("id_format")
            break
        if quota["provider"] not in export_usage.ALLOWED_PROVIDERS:
            problems.append("provider_allowlist")
            break
        if not isinstance(quota["usedPercent"], (int, float)):
            problems.append("usedPercent")
            break
        if quota["windowMinutes"] is not None and (
            not isinstance(quota["windowMinutes"], int) or quota["windowMinutes"] <= 0
        ):
            problems.append("windowMinutes")
            break
        if quota["resetsAt"] is not None and not isinstance(quota["resetsAt"], int):
            problems.append("resetsAt")
            break
        if not isinstance(quota["checkedAt"], int):
            problems.append("checkedAt")
            break

    dumped = json.dumps(payload)
    leaked = [marker for marker in FORBIDDEN_SUBSTRINGS if marker in dumped]
    leaked.extend(name for name in raw_names if name and name in dumped)
    if leaked:
        problems.append("forbidden_markers")

    with tempfile.TemporaryDirectory() as tmp:
        out = Path(tmp) / "private" / "usage.json"
        export_usage.atomic_write_json(out, payload)
        written = json.loads(out.read_text(encoding="utf-8"))
        if written["version"] != 1 or len(written["quotas"]) != len(payload["quotas"]):
            problems.append("atomic_write")

    report = {
        "cache": cache_summary,
        "export_quota_count": len(payload.get("quotas", [])),
        "export_unique_ids": len(set(ids)),
        "export_providers": sorted({q["provider"] for q in payload.get("quotas", [])}),
        "export_labels": sorted({q["label"] for q in payload.get("quotas", [])}),
        "ids_are_opaque": all(isinstance(i, str) and OPAQUE_ID.match(i) for i in ids),
        "checkedAt_all_int": all(isinstance(q.get("checkedAt"), int) for q in payload.get("quotas", [])),
        "forbidden_markers_found": leaked,
        "problems": problems,
        "ok": not problems and cache_summary["cache_exists"],
    }
    json.dump(report, sys.stdout, indent=2, ensure_ascii=False)
    sys.stdout.write("\n")
    return 0 if report["ok"] else 1


if __name__ == "__main__":
    sys.exit(main())
