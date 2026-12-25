#!/bin/bash
# Build and sign locally. Nothing is published by this script.
set -euo pipefail
cd "$(dirname "$0")/.."
source tools/env.sh
./tools/check-previews.sh
mkdir -p build/release
out="$PWD/build/release"
work=$(mktemp -d "$out/package.XXXXXXXX")
app="$work/Sumlet.app"
SUMLET_APP="$app" ./build.sh
codesign --verify --deep --strict "$app"
test "$(lipo -archs "$app/Contents/MacOS/Sumlet")" = arm64
# Exclude Unix ownership fields, local time offsets and Finder metadata.
(cd "$work" && TZ=UTC /usr/bin/zip -X -q -r Sumlet-arm64.zip Sumlet.app)
swiftc tools/SignRelease.swift -o build/sign-release
build/sign-release "$app/Contents/Info.plist" "$work/Sumlet-arm64.zip" "$work/Sumlet.update"
swiftc -O mac/Update.swift tools/UpdateTests.swift -o build/update-tests
build/update-tests "$work"
cp "$work/Sumlet-arm64.zip" "$work/Sumlet.update" "$out/"
echo "Tested release in $out"
echo "Local app at $app"
shasum -a 256 "$out/Sumlet-arm64.zip"
