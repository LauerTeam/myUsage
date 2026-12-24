#!/bin/zsh
# Opt-in: entfernt nur die eigene Serve-Route /usage.json. Funnel wird nicht verwendet.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
PYTHON="${PYTHON:-/usr/bin/python3}"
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
STATUS_JSON="$(read_status_json "$TS")"
DECISION="$(inspect_status inspect-disable "$STATUS_JSON")" || {
  echo "Die Route /usage.json gehört nicht diesem Export oder der Status ist unbekannt. Keine Änderung." >&2
  print -r -- "$DECISION" >&2
  exit 1
}

ACTION="$(print -r -- "$DECISION" | "$PYTHON" -c 'import json,sys; print(json.load(sys.stdin)["action"])')"
if [[ "$ACTION" == "already" ]]; then
  echo "Eigene Route /usage.json ist nicht aktiv. Keine Änderung."
  exit 0
fi
if [[ "$ACTION" != "disable" ]]; then
  echo "Unerwartete Serve-Entscheidung. Keine Änderung." >&2
  print -r -- "$DECISION" >&2
  exit 1
fi

"$TS" serve --https=443 --set-path=/usage.json off

AFTER_JSON="$(read_status_json "$TS")"
AFTER="$(inspect_status inspect-disable "$AFTER_JSON")" || {
  echo "Nach dem Entfernen ist der Serve-Status unerwartet. Bitte manuell prüfen." >&2
  print -r -- "$AFTER" >&2
  exit 1
}
AFTER_ACTION="$(print -r -- "$AFTER" | "$PYTHON" -c 'import json,sys; print(json.load(sys.stdin)["action"])')"
if [[ "$AFTER_ACTION" != "already" ]]; then
  echo "Eigene Route /usage.json ist noch vorhanden." >&2
  print -r -- "$AFTER" >&2
  exit 1
fi

echo "Eigene Serve-Route /usage.json entfernt. Andere Routen blieben unberührt."
