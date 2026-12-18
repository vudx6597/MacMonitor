#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
git diff --quiet HEAD -- || { echo 'Commit changes before packaging.' >&2; exit 1; }
mkdir -p .build/releases
work=$(mktemp -d "$PWD/.build/package.XXXXXX")
trap 'rm -rf "$work"' EXIT
git archive HEAD | tar -xf - -C "$work"
out="$PWD/.build/releases"
cd "$work"
export COPYFILE_DISABLE=1
./build.sh arm64 x86_64
app=MacMonitor.app
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
name="MacMonitor-$version-universal"
lipo "$app/Contents/MacOS/MacMonitor" -verify_arch arm64 x86_64
codesign --verify --strict --all-architectures "$app"
./test.sh
mkdir disk
ditto --norsrc "$app" "disk/$app"
ln -s /Applications disk/Applications
ditto -c -k --keepParent --norsrc "$app" "$name.zip"
hdiutil create -quiet -volname MacMonitor -fs HFS+ -srcfolder disk -format UDZO "$name.dmg"
codesign --force --sign - "$name.dmg"
codesign --verify --strict "$name.dmg"
hdiutil verify "$name.dmg"
unzip -tq "$name.zip"
shasum -a 256 "$name.dmg" "$name.zip" > SHA256SUMS.txt
mkdir -p "$out/$version"
cp "$name.dmg" "$name.zip" SHA256SUMS.txt "$out/$version/"
echo "$out/$version"
