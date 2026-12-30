#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
APP="Macintosh Island.app"
mkdir -p "$APP/Contents/MacOS"
cp Info.plist "$APP/Contents/Info.plist"
xcrun swiftc -O -target "$(uname -m)-apple-macos13.0" -framework AppKit -framework SwiftUI -framework IOKit -framework QuartzCore -framework Network -framework CoreAudio -framework AudioToolbox Sources/main.swift Sources/Rhythm.swift -o "$APP/Contents/MacOS/MacintoshIsland"
codesign --force --sign - "$APP"
plutil -lint "$APP/Contents/Info.plist"
"$APP/Contents/MacOS/MacintoshIsland" --self-test
