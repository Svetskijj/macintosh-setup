#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
APP="Macintosh Settings.app"
mkdir -p "$APP/Contents/MacOS"
cp Info.plist "$APP/Contents/Info.plist"
mkdir -p "$APP/Contents/Resources"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
xcrun swiftc -O -target "$(uname -m)-apple-macos13.0" -framework AppKit -framework SwiftUI -framework IOKit Sources/main.swift Sources/AppLanguage.swift -o "$APP/Contents/MacOS/MacintoshSettings"
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"
"$APP/Contents/MacOS/MacintoshSettings" --self-test
