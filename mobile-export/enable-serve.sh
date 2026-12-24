#!/bin/zsh
# Opt-in: Tailscale Serve (HTTPS, nur Tailnet) für genau /usage.json.
# Funnel wird weder eingeschaltet noch verwendet.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
PYTHON="${PYTHON:-/usr/bin/python3}"
PORT=17831
TARGET="http://127.0.0.1:${PORT}/usage.json"
TAILSCALE="${TAILSCALE:-}"

find_tailscale() {
  if [[ -n "$TAILSCALE" && -x "$TAILSCALE" ]]; then
    echo "$TAILSCALE"
    return
  fi
  for candidate in \
    /usr/local/bin/tailscale \
    /opt/homebrew/bin/tailscale \
    /Applications/Tailscale.app/Contents/MacOS/Tailscale
  do
    if [[ -x "$candidate" ]]; then
      echo "$candidate"
      return
    fi
  done
  echo "tailscale CLI nicht gefunden." >&2
  exit 1
}

read_status_json() {
  local ts="$1"
  local out
  if ! out="$("$ts" serve status --json 2>/dev/null)"; then
    echo "Serve-Status konnte nicht gelesen werden. Abbruch ohne Änderung." >&2
    exit 1
  fi
  print -r -- "$out"
}

inspect_status() {
  local command="$1"
  local json="$2"
  local tmp
  tmp="$(mktemp)"
  print -r -- "$json" > "$tmp"
  if ! "$PYTHON" "$ROOT/serve_guard.py" "$command" --status-file "$tmp"; then
    rm -f "$tmp"
    return 2
  fi
  rm -f "$tmp"
}

TS="$(find_tailscale)"

if ! curl -fsS --max-time 2 "http://127.0.0.1:${PORT}/usage.json" >/dev/null; then
  echo "Lokaler Dienst auf 127.0.0.1:${PORT}/usage.json antwortet nicht." >&2
  echo "Zuerst ./install-launchd.sh ausführen oder serve_usage.py starten." >&2
  exit 1
fi

STATUS_JSON="$(read_status_json "$TS")"
DECISION="$(inspect_status inspect-enable "$STATUS_JSON")" || {
  echo "Port 443 ist belegt, Funnel ist aktiv oder der Serve-Status ist unbekannt. Keine Änderung." >&2
  print -r -- "$DECISION" >&2
  exit 1
}

ACTION="$(print -r -- "$DECISION" | "$PYTHON" -c 'import json,sys; print(json.load(sys.stdin)["action"])')"
if [[ "$ACTION" == "already" ]]; then
  echo "Eigene Route /usage.json ist bereits aktiv. Keine Änderung."
  exit 0
fi
if [[ "$ACTION" != "enable" ]]; then
  echo "Unerwartete Serve-Entscheidung. Keine Änderung." >&2
  print -r -- "$DECISION" >&2
  exit 1
fi

"$TS" serve --bg --https=443 --set-path=/usage.json "$TARGET"

AFTER_JSON="$(read_status_json "$TS")"
AFTER="$(inspect_status inspect-enable "$AFTER_JSON")" || {
  echo "Nach dem Setzen ist der Serve-Status unerwartet. Bitte manuell prüfen." >&2
  print -r -- "$AFTER" >&2
  exit 1
}
AFTER_ACTION="$(print -r -- "$AFTER" | "$PYTHON" -c 'import json,sys; print(json.load(sys.stdin)["action"])')"
if [[ "$AFTER_ACTION" != "already" ]]; then
  echo "Eigene Route /usage.json wurde nicht bestätigt." >&2
  print -r -- "$AFTER" >&2
  exit 1
fi

echo "Serve aktiv: nur /usage.json im privaten Tailnet. Funnel bleibt aus."
