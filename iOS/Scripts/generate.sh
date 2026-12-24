#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")/.."
if ! command -v xcodegen >/dev/null 2>&1; then
  echo "XcodeGen fehlt. Installation: brew install xcodegen" >&2
  exit 1
fi
xcodegen generate
echo "Erzeugt: $(pwd)/myUsage.xcodeproj"
echo "Schema: myUsage"
