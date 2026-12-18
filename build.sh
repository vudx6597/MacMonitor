#!/bin/bash
# Builds MacMonitor.app (ad-hoc signed, hardened runtime) next to this script.
set -eu
cd "$(dirname "$0")"
swift build -c release --product MacMonitor
bin="$(swift build -c release --show-bin-path)/MacMonitor"
app=MacMonitor.app/Contents
rm -rf MacMonitor.app
mkdir -p "$app/MacOS" "$app/Resources"
cat > "$app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleName</key><string>MacMonitor</string>
<key>CFBundleExecutable</key><string>MacMonitor</string>
<key>CFBundleIdentifier</key><string>local.daovu.MacMonitor</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>2</string>
<key>CFBundleShortVersionString</key><string>2.0</string>
<key>CFBundleIconFile</key><string>Monitor</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
mkdir -p .build/Monitor.iconset
swift -module-cache-path .build/cache Tools/Icon.swift
iconutil -c icns .build/Monitor.iconset -o "$app/Resources/Monitor.icns"
cp "$bin" "$app/MacOS/MacMonitor"
codesign --force --options runtime --sign - MacMonitor.app
