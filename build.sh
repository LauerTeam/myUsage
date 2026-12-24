#!/bin/zsh
# Baut "T3 Usage.app" nach ~/Applications
set -e
cd "$(dirname "$0")"
# OUT_DIR und VERSION lassen sich von außen setzen (z. B. in GitHub Actions)
OUT_DIR="${OUT_DIR:-$HOME/Applications}"
VERSION="${VERSION:-1.0.0}"
APP="$OUT_DIR/T3 Usage.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp icon/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
swiftc -O -parse-as-library -target arm64-apple-macos14.0 \
  -o "$APP/Contents/MacOS/T3Usage" T3UsageBar.swift
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>T3 Usage</string>
  <key>CFBundleDisplayName</key><string>T3 Usage</string>
  <key>CFBundleIdentifier</key><string>local.jjl.t3usage</string>
  <key>CFBundleExecutable</key><string>T3Usage</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$APP"
echo "Gebaut: $APP"
