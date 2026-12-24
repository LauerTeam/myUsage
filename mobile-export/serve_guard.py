#!/usr/bin/env python3
"""Prüft Tailscale-Serve-Status als JSON, bevor /usage.json gesetzt oder entfernt wird."""
from __future__ import annotations

import argparse
import json
import sys
from typing import Any, Dict, Iterable, List, Optional, Tuple

HTTPS_PORT = 443
OWN_PATH = "/usage.json"
OWN_TARGET = "http://127.0.0.1:17831/usage.json"


class ServeStateError(Exception):
    pass


def proxy_target(value: Any) -> str:
    """Gibt das Proxy-Ziel unverändert zurück. Nur umgebender Leerraum wird entfernt."""
    if not isinstance(value, str):
        return ""
    return value.strip()


def hostport_port(value: str) -> int:
    if not isinstance(value, str) or ":" not in value:
        raise ServeStateError("ungültiger HostPort")
    port_text = value.rsplit(":", 1)[1]
    if not port_text.isdigit():
        raise ServeStateError("ungültiger Port in HostPort")
    return int(port_text)


def as_dict(value: Any, name: str) -> Dict[str, Any]:
    if value is None:
        return {}
    if not isinstance(value, dict):
        raise ServeStateError("%s ist kein Objekt" % name)
    return value


def iter_configs(root: Dict[str, Any]) -> Iterable[Dict[str, Any]]:
    yield root
    foreground = root.get("Foreground")
    if foreground is None:
        return
    if not isinstance(foreground, dict):
        raise ServeStateError("Foreground ist kein Objekt")
    for item in foreground.values():
        if not isinstance(item, dict):
            raise ServeStateError("Foreground-Eintrag ist kein Objekt")
        if "Foreground" in item and item.get("Foreground"):
            raise ServeStateError("verschachteltes Foreground")
        yield item


def parse_status(raw: str) -> Dict[str, Any]:
    text = (raw or "").strip()
    if not text:
        raise ServeStateError("leerer Serve-Status")
    try:
        data = json.loads(text)
    except json.JSONDecodeError as exc:
        raise ServeStateError("Serve-Status ist kein JSON") from exc
    if not isinstance(data, dict):
        raise ServeStateError("Serve-Status ist kein Objekt")
    return data


def collect_routes(config: Dict[str, Any]) -> Tuple[List[Dict[str, Any]], bool, bool]:
    routes: List[Dict[str, Any]] = []
    port_busy = False
    funnel_on = False

    for cfg in iter_configs(config):
        tcp = as_dict(cfg.get("TCP"), "TCP")
        web = as_dict(cfg.get("Web"), "Web")
        allow = as_dict(cfg.get("AllowFunnel"), "AllowFunnel")
        services = cfg.get("Services")
        if services not in (None, {}) and not isinstance(services, dict):
            raise ServeStateError("Services ist kein Objekt")

        for port_key, handler in tcp.items():
            if str(port_key) != str(HTTPS_PORT):
                continue
            if not isinstance(handler, dict):
                raise ServeStateError("TCP-Handler ist kein Objekt")
            port_busy = True
            if handler.get("TCPForward") or handler.get("TerminateTLS") or handler.get("HTTP"):
                routes.append({"path": None, "proxy": None, "kind": "tcp"})

        for hostport, server in web.items():
            if hostport_port(hostport) != HTTPS_PORT:
                continue
            if not isinstance(server, dict):
                raise ServeStateError("Web-Server ist kein Objekt")
            handlers = as_dict(server.get("Handlers"), "Handlers")
            if handlers:
                port_busy = True
            for path, handler in handlers.items():
                if not isinstance(path, str) or not isinstance(handler, dict):
                    raise ServeStateError("Handler ist ungültig")
                proxy = handler.get("Proxy")
                routes.append(
                    {
                        "path": path,
                        "proxy": proxy_target(proxy),
                        "kind": "web",
                        "raw": handler,
                    }
                )

        for hostport, enabled in allow.items():
            if hostport_port(str(hostport)) != HTTPS_PORT:
                continue
            if not isinstance(enabled, bool):
                raise ServeStateError("AllowFunnel-Wert ist ungültig")
            if enabled:
                funnel_on = True
                port_busy = True

        if isinstance(services, dict):
            for service in services.values():
                if not isinstance(service, dict):
                    raise ServeStateError("Service-Eintrag ist kein Objekt")
                svc_tcp = as_dict(service.get("TCP"), "Service.TCP")
                svc_web = as_dict(service.get("Web"), "Service.Web")
                if str(HTTPS_PORT) in {str(k) for k in svc_tcp} or any(
                    hostport_port(hp) == HTTPS_PORT for hp in svc_web
                ):
                    port_busy = True
                    routes.append({"path": None, "proxy": None, "kind": "service"})

    return routes, port_busy, funnel_on


def own_route(route: Dict[str, Any]) -> bool:
    return (
        route.get("kind") == "web"
        and route.get("path") == OWN_PATH
        and route.get("proxy") == OWN_TARGET
        and not any(route.get("raw", {}).get(key) for key in ("Path", "Text", "Redirect"))
    )


def inspect_enable(raw: str) -> Dict[str, Any]:
    config = parse_status(raw)
    routes, port_busy, funnel_on = collect_routes(config)
    own = [route for route in routes if own_route(route)]
    foreign = [route for route in routes if not own_route(route)]
    if funnel_on:
        return {"ok": False, "action": "refuse", "reason": "funnel_on_443"}
    if own and not foreign and port_busy:
        return {"ok": True, "action": "already", "reason": "own_route_present"}
    if port_busy or foreign or own:
        return {"ok": False, "action": "refuse", "reason": "port_443_occupied"}
    return {"ok": True, "action": "enable", "reason": "port_443_free"}


def inspect_disable(raw: str) -> Dict[str, Any]:
    config = parse_status(raw)
    routes, _port_busy, funnel_on = collect_routes(config)
    own = [route for route in routes if own_route(route)]
    path_routes = [route for route in routes if route.get("path") == OWN_PATH]
    if funnel_on and own:
        return {"ok": False, "action": "refuse", "reason": "funnel_on_443"}
    if path_routes and not own:
        return {"ok": False, "action": "refuse", "reason": "foreign_usage_route"}
    if own and len(path_routes) == 1:
        return {"ok": True, "action": "disable", "reason": "own_route_present"}
    if not path_routes:
        return {"ok": True, "action": "already", "reason": "own_route_absent"}
    return {"ok": False, "action": "refuse", "reason": "unknown_usage_route"}


def main(argv: Optional[List[str]] = None) -> int:
    parser = argparse.ArgumentParser(description="Tailscale-Serve-Status prüfen")
    parser.add_argument("command", choices=("inspect-enable", "inspect-disable"))
    parser.add_argument("--status-file", help="JSON-Datei statt stdin")
    args = parser.parse_args(argv)
    raw = Path_read(args.status_file) if args.status_file else sys.stdin.read()
    try:
        result = inspect_enable(raw) if args.command == "inspect-enable" else inspect_disable(raw)
    except ServeStateError as exc:
        result = {"ok": False, "action": "refuse", "reason": "unknown_state", "detail": str(exc)}
    json.dump(result, sys.stdout, ensure_ascii=False)
    sys.stdout.write("\n")
    return 0 if result.get("ok") else 2


def Path_read(path: str) -> str:
    with open(path, "r", encoding="utf-8") as handle:
        return handle.read()


if __name__ == "__main__":
    sys.exit(main())
