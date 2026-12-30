#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
APP="Macintosh Maintenance.app"
mkdir -p "$APP/Contents/MacOS"
cp Info.plist "$APP/Contents/Info.plist"
mkdir -p "$APP/Contents/Resources"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
xcrun swiftc -O -target "$(uname -m)-apple-macos13.0" -framework AppKit -framework SwiftUI -framework CryptoKit Sources/Main.swift -o "$APP/Contents/MacOS/MacintoshMaintenance"
codesign --force --sign - "$APP"
plutil -lint "$APP/Contents/Info.plist"
"$APP/Contents/MacOS/MacintoshMaintenance" --self-test
