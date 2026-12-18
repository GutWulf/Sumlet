#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
source tools/env.sh
mkdir -p build/Sumlet.iconset
cargo build --manifest-path engine/Cargo.toml --release
if [[ ! -f build/Sumlet.icns || tools/Icon.swift -nt build/Sumlet.icns || mac/Mark.swift -nt build/Sumlet.icns || tools/compress_icon.py -nt build/Sumlet.icns ]]; then
    swiftc tools/Icon.swift mac/Mark.swift -o build/icon
    build/icon
    iconutil -c icns -o build/Sumlet.icns build/Sumlet.iconset
    python3 tools/compress_icon.py build/Sumlet.icns
fi
app="${SUMLET_APP:-Sumlet.app}"
flags=()
if [[ "${1:-}" == test ]]; then
    app=build/Test.app
    flags=(-D QA)
    cargo test --manifest-path engine/Cargo.toml
fi
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp mac/Info.plist "$app/Contents/"
if [[ "${1:-}" == test ]]; then
    plutil -replace CFBundleIdentifier -string local.sumlet.qa "$app/Contents/Info.plist"
fi
cp mac/ecb.xml mac/rub.json build/Sumlet.icns "$app/Contents/Resources/"
swiftc -target arm64-apple-macos13 -Osize -whole-module-optimization -import-objc-header mac/Bridge.h \
  mac/*.swift ${flags[@]+"${flags[@]}"} build/target/release/libsumlet.a -Xlinker -dead_strip -Xlinker -no_exported_symbols -o build/Sumlet
strip -x build/Sumlet
cp build/Sumlet "$app/Contents/MacOS/"
codesign --force -s - "$app"
codesign --verify --strict "$app"
du -sh "$app"
