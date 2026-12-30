#!/bin/bash
set -euo pipefail
BASE="$(cd "$(dirname "$0")" && pwd)"
APP="$BASE/Macintosh Workspace Panel.app"
if [ -e "$APP" ]; then echo "Output exists; choose a fresh source copy to rebuild."; exit 1; fi
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/Icons"
cp "$BASE/Info.plist" "$APP/Contents/Info.plist"
# Reuse the complete original public glyph set, not any private installation map.
ASSETS="$BASE/../pixel-icons"
cp "$ASSETS/Source-Pixel-32/"*.png "$APP/Contents/Resources/Icons/"
cp "$ASSETS/Extension-Source-Pixel-32/"*.png "$APP/Contents/Resources/Icons/"
cp "$BASE/ExtraIcons/"*.png "$APP/Contents/Resources/Icons/"
xcrun swiftc -parse-as-library -O -target arm64-apple-macos13.0 "$BASE/Launcher.swift" -o "$APP/Contents/MacOS/MacintoshWorkspacePanel" -framework SwiftUI -framework AppKit
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"
"$APP/Contents/MacOS/MacintoshWorkspacePanel" --self-test
printf 'Built and self-tested; no install or launch.\n'
