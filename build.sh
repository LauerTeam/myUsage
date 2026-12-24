#!/bin/zsh
# Baut "T3 Usage.app" nach ~/Applications
set -e
cd "$(dirname "$0")"
APP="$HOME/Applications/T3 Usage.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
swiftc -O -parse-as-library -target arm64-apple-macos14.0 \
  -o "$APP/Contents/MacOS/T3Usage" T3UsageBar.swift
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>T3 Usage</string>
  <key>CFBundleDisplayName</key><string>T3 Usage</string>
  <key>CFBundleIdentifier</key><string>local.jjl.t3usage</string>
  <key>CFBundleExecutable</key><string>T3Usage</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP"
echo "Gebaut: $APP"
