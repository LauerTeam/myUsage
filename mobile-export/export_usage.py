#!/usr/bin/env python3
"""Exportiert T3-Nutzungslimits als bereinigtes usage.json.

Liest ~/.t3/caches/*.json mit derselben Auswahl wie T3UsageBar.swift:
enabled != false, Feld usageLimits.windows, ISO-8601-Zeiten.
IDs sind stabile Hashes, Anbieter und Labels kommen aus einer Allowlist.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import sys
import tempfile
import time
from datetime import datetime, timezone
from pathlib import Path
from typing import Any, Dict, Iterable, List, Optional

CONTRACT_VERSION = 1
DEFAULT_CACHE_DIR = Path.home() / ".t3" / "caches"
DEFAULT_OUT_DIR = Path.home() / "Library" / "Application Support" / "T3UsageExport"
DEFAULT_OUT_FILE = DEFAULT_OUT_DIR / "usage.json"

GENERIC_LABELS = {"Session", "Weekly", "Monthly", "Overall", "Daily"}
NAME_PREFIXES = ("JJL ./. ", "JJL ./.", "JJL ")
FALLBACK_PROVIDER = "Other"
FALLBACK_LABEL = "?"
ALLOWED_PROVIDERS = {
    "Claude",
    "Claude API",
    "Codex",
    "Codex API",
    "Grok",
    "AG",
    "Cursor",
    FALLBACK_PROVIDER,
}
CUSTOM_LABELS = {
    "Other Models": "OM",
    "Cursor Models": "CM",
    "Fable": "F",
}
ALLOWED_LABELS = {"5H", "7D", "30D", "1D", "OM", "CM", "F", FALLBACK_LABEL}


def parse_iso8601(value: Any) -> Optional[datetime]:
    if not isinstance(value, str) or not value.strip():
        return None
    text = value.strip()
    if text.endswith("Z"):
        text = text[:-1] + "+00:00"
    try:
        dt = datetime.fromisoformat(text)
    except ValueError:
        return None
    if dt.tzinfo is None:
        dt = dt.replace(tzinfo=timezone.utc)
    return dt


def unix_seconds(value: Any) -> Optional[int]:
    if isinstance(value, bool):
        return None
    if isinstance(value, (int, float)):
        return int(value)
    dt = parse_iso8601(value)
    if dt is None:
        return None
    return int(dt.timestamp())


def as_number(value: Any) -> Optional[float]:
    if isinstance(value, bool) or value is None:
        return None
    if isinstance(value, (int, float)):
        return float(value)
    return None


def clean_name(name: str) -> str:
    cleaned = name
    for prefix in NAME_PREFIXES:
        if cleaned.startswith(prefix):
            cleaned = cleaned[len(prefix) :]
    return cleaned.strip()


def looks_sensitive(value: str) -> bool:
    lowered = value.lower()
    if "@" in value:
        return True
    return any(token in lowered for token in ("token", "secret", "password", "apikey", "bearer "))


def allow_provider(name: str) -> str:
    if name in ALLOWED_PROVIDERS and not looks_sensitive(name):
        return name
    return FALLBACK_PROVIDER


def allow_label(label: str) -> str:
    if label in ALLOWED_LABELS and not looks_sensitive(label):
        return label
    if label[:-1].isdigit() and label[-1:] in {"H", "D"} and not looks_sensitive(label):
        return label
    return FALLBACK_LABEL


def short_name(display_name: str, provider_id: str) -> str:
    n = display_name.lower()
    i = provider_id.lower()
    if looks_sensitive(display_name) or looks_sensitive(provider_id):
        base = FALLBACK_PROVIDER
    elif "grok" in n:
        base = "Grok"
    elif "antigravity" in n or "antigravity" in i:
        base = "AG"
    elif "anthropic" in n or "claude" in i:
        base = "Claude"
    elif "openai" in n or "codex" in i:
        base = "Codex"
    elif "cursor" in n:
        base = "Cursor"
    else:
        base = FALLBACK_PROVIDER
    if i.endswith("_api") and base != FALLBACK_PROVIDER:
        base += " API"
    return allow_provider(base)


def window_short(kind: str, label: str, duration_mins: Optional[float]) -> str:
    if label in CUSTOM_LABELS:
        return allow_label(CUSTOM_LABELS[label])
    if label and label not in GENERIC_LABELS:
        return FALLBACK_LABEL
    if kind == "session":
        return "5H"
    if kind == "weekly":
        return "7D"
    if kind == "monthly":
        return "30D"
    if kind == "daily":
        return "1D"
    if duration_mins is not None and duration_mins > 0:
        if duration_mins >= 1440:
            return allow_label("%dD" % int(duration_mins / 1440))
        return allow_label("%dH" % int(duration_mins / 60))
    return FALLBACK_LABEL


def window_minutes(duration: Optional[float]) -> Optional[int]:
    if duration is not None and duration > 0:
        return int(duration)
    return None


def opaque_quota_id(provider_key: str, window_key: str) -> str:
    material = "t3usage.v1\0%s\0%s" % (provider_key, window_key)
    return "q" + hashlib.sha256(material.encode("utf-8")).hexdigest()[:20]


def unique_id(base: str, used: set) -> str:
    candidate = base
    n = 2
    while candidate in used:
        candidate = "%s%x" % (base, n)
        n += 1
    used.add(candidate)
    return candidate


def load_json(path: Path) -> Optional[Dict[str, Any]]:
    try:
        data = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, UnicodeError, json.JSONDecodeError):
        return None
    return data if isinstance(data, dict) else None


def iter_cache_files(cache_dir: Path) -> Iterable[Path]:
    if not cache_dir.is_dir():
        return []
    return sorted(p for p in cache_dir.iterdir() if p.is_file() and p.suffix == ".json")


def quotas_from_cache(cache_dir: Path) -> List[Dict[str, Any]]:
    quotas: List[Dict[str, Any]] = []
    used_ids = set()
    for path in iter_cache_files(cache_dir):
        obj = load_json(path)
        if obj is None:
            continue
        if obj.get("enabled") is False:
            continue
        usage = obj.get("usageLimits")
        if not isinstance(usage, dict):
            continue
        windows = usage.get("windows")
        if not isinstance(windows, list) or not windows:
            continue
        checked_at = unix_seconds(usage.get("checkedAt"))
        if checked_at is None:
            continue
        provider_key = path.stem
        display = obj.get("displayName")
        name = clean_name(display) if isinstance(display, str) and display.strip() else ""
        provider = short_name(name, provider_key)
        for index, window in enumerate(windows):
            if not isinstance(window, dict):
                continue
            used = as_number(window.get("usedPercent"))
            if used is None:
                continue
            raw_id = window.get("id")
            window_key = raw_id.strip() if isinstance(raw_id, str) and raw_id.strip() else None
            kind = window.get("kind") if isinstance(window.get("kind"), str) else ""
            label = window.get("label") if isinstance(window.get("label"), str) else ""
            if window_key is None:
                window_key = kind or ("window-%d" % index)
            quota_id = unique_id(opaque_quota_id(provider_key, window_key), used_ids)
            duration = as_number(window.get("windowDurationMins"))
            minutes = window_minutes(duration)
            resets = window.get("resetsAt")
            resets_at = unix_seconds(resets) if resets is not None else None
            quotas.append(
                {
                    "id": quota_id,
                    "provider": provider,
                    "label": window_short(kind, label, duration),
                    "usedPercent": used,
                    "windowMinutes": minutes,
                    "resetsAt": resets_at,
                    "checkedAt": checked_at,
                }
            )
    quotas.sort(key=lambda item: item["id"])
    return quotas


def build_payload(cache_dir: Path, now: Optional[int] = None) -> Dict[str, Any]:
    generated = int(time.time()) if now is None else int(now)
    return {
        "version": CONTRACT_VERSION,
        "generatedAt": generated,
        "quotas": quotas_from_cache(cache_dir),
    }


def ensure_private_dir(path: Path) -> None:
    path.mkdir(parents=True, exist_ok=True)
    os.chmod(path, 0o700)


def atomic_write_json(path: Path, payload: Dict[str, Any]) -> None:
    ensure_private_dir(path.parent)
    data = json.dumps(payload, ensure_ascii=False, indent=2, sort_keys=False) + "\n"
    fd, tmp_name = tempfile.mkstemp(prefix=".usage.", suffix=".tmp", dir=str(path.parent))
    tmp_path = Path(tmp_name)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as handle:
            handle.write(data)
            handle.flush()
            os.fsync(handle.fileno())
        os.chmod(tmp_path, 0o600)
        os.replace(tmp_path, path)
        os.chmod(path, 0o600)
    except Exception:
        try:
            tmp_path.unlink()
        except OSError:
            pass
        raise


def parse_args(argv: Optional[List[str]] = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="T3-Nutzungslimits nach usage.json exportieren")
    parser.add_argument("--cache-dir", type=Path, default=DEFAULT_CACHE_DIR)
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT_FILE)
    parser.add_argument("--stdout", action="store_true", help="JSON nach stdout, ohne Datei zu schreiben")
    parser.add_argument("--now", type=int, default=None, help=argparse.SUPPRESS)
    return parser.parse_args(argv)


def main(argv: Optional[List[str]] = None) -> int:
    args = parse_args(argv)
    payload = build_payload(args.cache_dir, now=args.now)
    if args.stdout:
        json.dump(payload, sys.stdout, ensure_ascii=False, indent=2)
        sys.stdout.write("\n")
        return 0
    atomic_write_json(args.out, payload)
    return 0


if __name__ == "__main__":
    sys.exit(main())
