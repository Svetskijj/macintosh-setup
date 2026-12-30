#!/bin/bash
set -euo pipefail
P="$(cd "$(dirname "$0")" && pwd)"
APP="$P/Macintosh System Care.app"
if [[ "$(uname -s)" != Darwin || "$(uname -m)" != arm64 ]]; then
  echo "This build requires Apple Silicon macOS." >&2; exit 1
fi
mkdir -p "$P/BuildCache" "$APP/Contents/MacOS"
cp "$P/Info.plist" "$APP/Contents/Info.plist"
mkdir -p "$APP/Contents/Resources"
cp "$P/Resources/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
xcrun swiftc -O -swift-version 5 -parse-as-library -target arm64-apple-macos14.0 -module-cache-path "$P/BuildCache" -framework SwiftUI -framework AppKit -framework Network -framework IOKit -framework CryptoKit "$P/Sources/SystemCare.swift" -o "$APP/Contents/MacOS/MacintoshSystemCare"
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"
plutil -lint "$APP/Contents/Info.plist"
"$APP/Contents/MacOS/MacintoshSystemCare" --self-test
