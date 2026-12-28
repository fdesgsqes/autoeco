#!/bin/zsh
set -eu
cd "${0:A:h}"
mkdir -p .build
w="$PWD/.build"
export CLANG_MODULE_CACHE_PATH="$w/modules"
a="$w/AutoEco.app"
echo "$a" > "$w/path"
mkdir -p "$a/Contents/"{MacOS,Resources} "$w/AutoEco.iconset"
cp Info.plist "$a/Contents/"
swiftc Policy.swift Tests.swift -o "$w/tests"
"$w/tests"
swift Icon.swift "$w/AutoEco.iconset" "$a/Contents/Resources/AutoEco.icns"
swiftc -Osize -whole-module-optimization -target arm64-apple-macos27.0 App.swift Policy.swift -o "$a/Contents/MacOS/AutoEco"
codesign --force --sign - --options runtime "$a"
codesign --verify --deep --strict --verbose "$a"
