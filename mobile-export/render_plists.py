#!/usr/bin/env python3
"""Schreibt launchd-Plists mit plistlib, damit Pfade mit XML-Sonderzeichen sicher sind."""
from __future__ import annotations

import argparse
import plistlib
import sys
from pathlib import Path
from typing import List, Optional


def export_plist(python: str, export_py: str, cache_dir: str, out_file: str, out_dir: str, log_dir: str) -> dict:
    return {
        "Label": "local.jjl.t3usage.export",
        "ProgramArguments": [python, export_py, "--cache-dir", cache_dir, "--out", out_file],
        "StartInterval": 30,
        "RunAtLoad": True,
        "WorkingDirectory": out_dir,
        "StandardOutPath": str(Path(log_dir) / "export.log"),
        "StandardErrorPath": str(Path(log_dir) / "export.err"),
        "ProcessType": "Background",
    }


def serve_plist(python: str, serve_py: str, out_file: str, out_dir: str, log_dir: str) -> dict:
    return {
        "Label": "local.jjl.t3usage.serve",
        "ProgramArguments": [
            python,
            serve_py,
            "--file",
            out_file,
            "--host",
            "127.0.0.1",
            "--port",
            "17831",
        ],
        "RunAtLoad": True,
        "KeepAlive": True,
        "WorkingDirectory": out_dir,
        "StandardOutPath": str(Path(log_dir) / "serve.log"),
        "StandardErrorPath": str(Path(log_dir) / "serve.err"),
        "ProcessType": "Background",
    }


def write_plist(path: Path, payload: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    with path.open("wb") as handle:
        plistlib.dump(payload, handle, fmt=plistlib.FMT_XML, sort_keys=False)


def parse_args(argv: Optional[List[str]] = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="launchd-Plists für den T3-Export schreiben")
    parser.add_argument("--python", required=True)
    parser.add_argument("--export-py", required=True)
    parser.add_argument("--serve-py", required=True)
    parser.add_argument("--cache-dir", required=True)
    parser.add_argument("--out-file", required=True)
    parser.add_argument("--out-dir", required=True)
    parser.add_argument("--log-dir", required=True)
    parser.add_argument("--export-plist", required=True)
    parser.add_argument("--serve-plist", required=True)
    return parser.parse_args(argv)


def main(argv: Optional[List[str]] = None) -> int:
    args = parse_args(argv)
    write_plist(
        Path(args.export_plist),
        export_plist(args.python, args.export_py, args.cache_dir, args.out_file, args.out_dir, args.log_dir),
    )
    write_plist(
        Path(args.serve_plist),
        serve_plist(args.python, args.serve_py, args.out_file, args.out_dir, args.log_dir),
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
