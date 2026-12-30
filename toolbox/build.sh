#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
APP="Macintosh Toolbox.app"
mkdir -p "$APP/Contents/MacOS"
cp Info.plist "$APP/Contents/Info.plist"
tmp="$(mktemp -d)"
trap 'rmdir "$tmp" 2>/dev/null || true' EXIT
xcrun swiftc Sources/Core.swift Tests/main.swift -o "$tmp/coretest"
"$tmp/coretest"
# remove only our generated test executable
unlink "$tmp/coretest"
xcrun swiftc -O -target "$(uname -m)-apple-macos13.0" -framework SwiftUI Sources/Core.swift Sources/Toolbox.swift -o "$APP/Contents/MacOS/MacintoshToolbox"
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"
