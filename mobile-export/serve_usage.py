#!/usr/bin/env python3
"""Liefert ausschließlich GET/HEAD /usage.json auf 127.0.0.1.

Kein Verzeichnislisting, keine anderen Pfade. Gedacht als Backend für
Tailscale Serve. Bindet nur an localhost.
"""
from __future__ import annotations

import argparse
import sys
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from socketserver import TCPServer
from typing import List, Optional
from urllib.parse import unquote, urlparse

DEFAULT_OUT_DIR = Path.home() / "Library" / "Application Support" / "T3UsageExport"
DEFAULT_FILE = DEFAULT_OUT_DIR / "usage.json"
DEFAULT_HOST = "127.0.0.1"
DEFAULT_PORT = 17831
ALLOWED_PATH = "/usage.json"


class LocalThreadingHTTPServer(ThreadingHTTPServer):
    """Bindet ohne socket.getfqdn().

    HTTPServer.server_bind macht zwischen bind() und listen() einen Reverse-Lookup.
    Auf manchen macOS-CI-Runnern hängt der Lookup für 127.0.0.1 etwa 35 Sekunden;
    in der Zeit ist der Port gebunden, aber noch nicht erreichbar.
    """

    def server_bind(self) -> None:
        TCPServer.server_bind(self)
        host, port = self.server_address[:2]
        self.server_name = host
        self.server_port = port


class UsageHandler(BaseHTTPRequestHandler):
    usage_file = DEFAULT_FILE

    def log_message(self, format: str, *args) -> None:  # noqa: A003
        sys.stderr.write("%s - %s\n" % (self.address_string(), format % args))

    def _normalized_path(self) -> str:
        parsed = urlparse(self.path)
        path = unquote(parsed.path or "/")
        if path != "/" and path.endswith("/"):
            path = path.rstrip("/")
        return path

    def _reject(self, code: int, message: bytes) -> None:
        self.send_response(code)
        self.send_header("Content-Type", "text/plain; charset=utf-8")
        self.send_header("Content-Length", str(len(message)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(message)

    def _serve_usage(self) -> None:
        if self._normalized_path() != ALLOWED_PATH:
            self._reject(404, b"not found\n")
            return
        path = self.usage_file
        try:
            data = path.read_bytes()
        except OSError:
            self._reject(503, b"usage.json unavailable\n")
            return
        self.send_response(200)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.send_header("Cache-Control", "no-store")
        self.send_header("X-Content-Type-Options", "nosniff")
        self.end_headers()
        if self.command != "HEAD":
            self.wfile.write(data)

    def do_GET(self) -> None:  # noqa: N802
        self._serve_usage()

    def do_HEAD(self) -> None:  # noqa: N802
        self._serve_usage()

    def do_POST(self) -> None:  # noqa: N802
        self._reject(405, b"method not allowed\n")

    def do_PUT(self) -> None:  # noqa: N802
        self._reject(405, b"method not allowed\n")

    def do_DELETE(self) -> None:  # noqa: N802
        self._reject(405, b"method not allowed\n")


def parse_args(argv: Optional[List[str]] = None) -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="usage.json nur lokal unter /usage.json ausliefern")
    parser.add_argument("--file", type=Path, default=DEFAULT_FILE)
    parser.add_argument("--host", default=DEFAULT_HOST)
    parser.add_argument("--port", type=int, default=DEFAULT_PORT)
    return parser.parse_args(argv)


def main(argv: Optional[List[str]] = None) -> int:
    args = parse_args(argv)
    if args.host not in ("127.0.0.1", "::1", "localhost"):
        sys.stderr.write("Nur localhost ist erlaubt.\n")
        return 2
    UsageHandler.usage_file = args.file
    server = LocalThreadingHTTPServer((args.host, args.port), UsageHandler)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        server.server_close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
