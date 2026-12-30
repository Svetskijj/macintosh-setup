#!/bin/bash
set -euo pipefail
P="$(cd "$(dirname "$0")" && pwd)"; APP="$P/Macintosh Reminders.app"; mkdir -p "$P/BuildCache" "$APP/Contents/MacOS"
cp "$P/Info.plist" "$APP/Contents/Info.plist"
swiftc -O -swift-version 5 -parse-as-library -target arm64-apple-macos14.0 -module-cache-path "$P/BuildCache" -framework SwiftUI -framework EventKit "$P/Sources/GraphiteRemindersModule.swift" "$P/Sources/RemindersApp.swift" -o "$APP/Contents/MacOS/MacintoshReminders"
codesign --force --sign - "$APP";codesign --verify --strict "$APP"
"$APP/Contents/MacOS/MacintoshReminders" --self-test
