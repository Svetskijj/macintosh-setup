#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
APP="Macintosh Communications.app"
mkdir -p "$APP/Contents/MacOS"
cp Info.plist "$APP/Contents/Info.plist"
xcrun swiftc -O -target "$(uname -m)-apple-macos13.0" -framework AppKit -framework SwiftUI Sources/main.swift -o "$APP/Contents/MacOS/MacintoshCommunications"
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"
"$APP/Contents/MacOS/MacintoshCommunications" --self-test
