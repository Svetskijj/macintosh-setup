#!/bin/bash
set -euo pipefail
P="$(cd "$(dirname "$0")" && pwd)"
APP="$P/Macintosh Studio Native.app"
if [[ "$(uname -s)" != Darwin || "$(uname -m)" != arm64 ]]; then
  echo "This build requires Apple Silicon macOS." >&2; exit 1
fi
mkdir -p "$P/BuildCache" "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$P/Info.plist" "$APP/Contents/Info.plist"
for asset in "$P/Assets/"*.png; do cp "$asset" "$APP/Contents/Resources/"; done
xcrun swiftc -O -swift-version 5 -target arm64-apple-macos14.0 -module-cache-path "$P/BuildCache" -framework SwiftUI -framework AppKit -framework AVFoundation -framework ImageIO "$P/Sources/main.swift" -o "$APP/Contents/MacOS/MacintoshStudio"
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"
plutil -lint "$APP/Contents/Info.plist"
echo "Сборка готова: $APP"
if [[ "${1:-}" == "--self-test" ]]; then
  TEST_DIR="$(mktemp -d "$P/TestExports.XXXXXX")"
  "$APP/Contents/MacOS/MacintoshStudio" --self-test "$TEST_DIR"
fi
