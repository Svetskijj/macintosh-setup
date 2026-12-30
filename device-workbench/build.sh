#!/bin/bash
set -euo pipefail
BASE="$(cd "$(dirname "$0")" && pwd)"
APP="$BASE/Macintosh Device Workbench.app"
if [ -e "$APP" ]; then echo "Output exists; choose a fresh source copy."; exit 1; fi
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/Icons"
cp "$BASE/Info.plist" "$APP/Contents/Info.plist"
ASSETS="$BASE/../pixel-icons"
cp "$ASSETS/Source-Pixel-32/"*.png "$APP/Contents/Resources/Icons/"
cp "$ASSETS/Extension-Source-Pixel-32/"*.png "$APP/Contents/Resources/Icons/"
xcrun swiftc -parse-as-library -O -target arm64-apple-macos13.0 "$BASE/Workbench.swift" -o "$APP/Contents/MacOS/MacintoshDeviceWorkbench" -framework SwiftUI -framework AppKit
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"
"$APP/Contents/MacOS/MacintoshDeviceWorkbench" --self-test
printf 'Built and self-tested with mock runner only. No installation, physical launch or service change.\n'
