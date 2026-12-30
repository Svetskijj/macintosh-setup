#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
app="Build/Macintosh Black Hole.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Source/Assets/*.png Source/Assets/BlackHole.icns "$app/Contents/Resources/"
cp Source/Info.plist "$app/Contents/"
swiftc -target arm64-apple-macos13.0 Source/Session.swift Source/BlackHole.swift -o "$app/Contents/MacOS/Macintosh Black Hole"
codesign --force --sign - --entitlements Source/Entitlements.plist "$app"
codesign --verify --deep --strict "$app"
swiftc Source/Session.swift Tests/main.swift -o Build/tests
Build/tests
