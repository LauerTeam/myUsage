#!/bin/zsh
# Opt-in: entfernt die Export- und Serve-LaunchAgents. Tailscale bleibt unberührt.
set -euo pipefail

OUT_DIR="${T3_USAGE_EXPORT_DIR:-$HOME/Library/Application Support/T3UsageExport}"
AGENT_DIR="$HOME/Library/LaunchAgents"
UID_NUM="$(id -u)"
DOMAIN="gui/${UID_NUM}"
PURGE=0

if [[ "${1:-}" == "--purge" ]]; then
  PURGE=1
fi

launchctl bootout "$DOMAIN/local.jjl.t3usage.export" >/dev/null 2>&1 || true
launchctl bootout "$DOMAIN/local.jjl.t3usage.serve" >/dev/null 2>&1 || true
rm -f "$AGENT_DIR/local.jjl.t3usage.export.plist" "$AGENT_DIR/local.jjl.t3usage.serve.plist"

if [[ "$PURGE" -eq 1 ]]; then
  rm -rf "$OUT_DIR"
  echo "LaunchAgents entfernt und $OUT_DIR gelöscht."
else
  echo "LaunchAgents entfernt. Daten unter $OUT_DIR bleiben erhalten."
  echo "Vollständig löschen: $0 --purge"
fi
echo "Tailscale Serve/Funnel wurden nicht verändert."
