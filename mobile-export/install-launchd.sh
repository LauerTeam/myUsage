#!/bin/zsh
# Opt-in: installiert die Export- und localhost-Serve-Agenten für den aktuellen Benutzer.
# Aktiviert weder Tailscale Serve noch Funnel.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
PYTHON="${PYTHON:-/usr/bin/python3}"
OUT_DIR="${T3_USAGE_EXPORT_DIR:-$HOME/Library/Application Support/T3UsageExport}"
CACHE_DIR="${T3_USAGE_CACHE_DIR:-$HOME/.t3/caches}"
AGENT_DIR="$HOME/Library/LaunchAgents"
LOG_DIR="$OUT_DIR/logs"
OUT_FILE="$OUT_DIR/usage.json"
UID_NUM="$(id -u)"
DOMAIN="gui/${UID_NUM}"

if [[ ! -x "$PYTHON" ]]; then
  echo "Python nicht gefunden: $PYTHON" >&2
  exit 1
fi

mkdir -p "$OUT_DIR" "$LOG_DIR" "$AGENT_DIR"
chmod 700 "$OUT_DIR" "$LOG_DIR"

install -m 700 "$ROOT/export_usage.py" "$OUT_DIR/export_usage.py"
install -m 700 "$ROOT/serve_usage.py" "$OUT_DIR/serve_usage.py"

EXPORT_PLIST="$AGENT_DIR/local.jjl.t3usage.export.plist"
SERVE_PLIST="$AGENT_DIR/local.jjl.t3usage.serve.plist"

"$PYTHON" "$ROOT/render_plists.py" \
  --python "$PYTHON" \
  --export-py "$OUT_DIR/export_usage.py" \
  --serve-py "$OUT_DIR/serve_usage.py" \
  --cache-dir "$CACHE_DIR" \
  --out-file "$OUT_FILE" \
  --out-dir "$OUT_DIR" \
  --log-dir "$LOG_DIR" \
  --export-plist "$EXPORT_PLIST" \
  --serve-plist "$SERVE_PLIST"

chmod 644 "$EXPORT_PLIST" "$SERVE_PLIST"
plutil -lint "$EXPORT_PLIST" >/dev/null
plutil -lint "$SERVE_PLIST" >/dev/null

# Falls schon geladen, zuerst entladen, dann neu laden.
launchctl bootout "$DOMAIN/local.jjl.t3usage.export" >/dev/null 2>&1 || true
launchctl bootout "$DOMAIN/local.jjl.t3usage.serve" >/dev/null 2>&1 || true
launchctl bootstrap "$DOMAIN" "$EXPORT_PLIST"
launchctl bootstrap "$DOMAIN" "$SERVE_PLIST"
launchctl enable "$DOMAIN/local.jjl.t3usage.export"
launchctl enable "$DOMAIN/local.jjl.t3usage.serve"

echo "LaunchAgents geladen:"
echo "  local.jjl.t3usage.export  → schreibt $OUT_FILE alle 30s"
echo "  local.jjl.t3usage.serve   → http://127.0.0.1:17831/usage.json"
echo "Tailscale Serve und Funnel wurden nicht verändert."
echo "Als Nächstes die README: Tailscale Serve nur für /usage.json einrichten."
