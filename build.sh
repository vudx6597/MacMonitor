#!/bin/bash
# Builds MacMonitor.app (ad-hoc signed, hardened runtime) next to this script.
set -euo pipefail
cd "$(dirname "$0")"
if [ "$#" -eq 0 ]; then set -- "$(uname -m)"; fi
bins=()
for arch in "$@"; do
    swift build -c release --arch "$arch" --product MacMonitor
    bins+=("$(swift build -c release --arch "$arch" --show-bin-path)/MacMonitor")
done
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
lipo -create "${bins[@]}" -output "$app/MacOS/MacMonitor"
codesign --force --options runtime --sign - MacMonitor.app
