#!/bin/bash
# Builds BoltScope.app (ad-hoc signed, hardened runtime) next to this script.
set -euo pipefail
cd "$(dirname "$0")"
if [ "$#" -eq 0 ]; then set -- "$(uname -m)"; fi
bins=()
for arch in "$@"; do
    swift build -c release --arch "$arch" --product BoltScope -Xswiftc -Osize
    bins+=("$(swift build -c release --arch "$arch" --show-bin-path)/BoltScope")
done
app=BoltScope.app/Contents
rm -rf BoltScope.app
mkdir -p "$app/MacOS" "$app/Resources"
# Keep the original bundle identifier so existing preferences carry over.
cat > "$app/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleName</key><string>BoltScope</string>
<key>CFBundleDisplayName</key><string>BoltScope</string>
<key>CFBundleExecutable</key><string>BoltScope</string>
<key>CFBundleIdentifier</key><string>local.daovu.MacMonitor</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>4</string>
<key>CFBundleShortVersionString</key><string>2.1.1</string>
<key>CFBundleIconFile</key><string>Monitor</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
mkdir -p .build/Monitor.iconset
swift -module-cache-path .build/cache Tools/Icon.swift
iconutil -c icns .build/Monitor.iconset -o "$app/Resources/Monitor.icns"
lipo -create "${bins[@]}" -output "$app/MacOS/BoltScope"
# Keep symbols in SwiftPM output for diagnostics, strip only the packaged copy.
strip -S -x "$app/MacOS/BoltScope"
codesign --force --options runtime --sign - BoltScope.app
