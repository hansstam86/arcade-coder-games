#!/bin/bash
# Build ArcadeCoder.app (release, ad-hoc signed) next to this script's package.
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --product ArcadeCoder 2>&1 | grep -E "error|Compiling|Build" | tail -3
APP="ArcadeCoder.app"
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS"
cp .build/release/ArcadeCoder "$APP/Contents/MacOS/ArcadeCoder"
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>local.hans.arcadecoder</string>
  <key>CFBundleName</key><string>Arcade Coder</string>
  <key>CFBundleExecutable</key><string>ArcadeCoder</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSBluetoothAlwaysUsageDescription</key><string>Arcade Coder talks to your Arcade Coder board over Bluetooth LE.</string>
</dict></plist>
P
codesign --force --deep -s - "$APP"
echo "Built $(pwd)/$APP"
