#!/bin/bash
set -euo pipefail
P="$(cd "$(dirname "$0")" && pwd)"; APP="$P/Macintosh Calendar.app"; mkdir -p "$P/BuildCache" "$APP/Contents/MacOS"
cp "$P/Info.plist" "$APP/Contents/Info.plist"
swiftc -O -swift-version 5 -parse-as-library -target arm64-apple-macos14.0 -module-cache-path "$P/BuildCache" -framework SwiftUI -framework EventKit -framework AppKit "$P/Sources/GraphiteCalendarModule.swift" "$P/Sources/CalendarApp.swift" -o "$APP/Contents/MacOS/MacintoshCalendar"
codesign --force --sign - "$APP";codesign --verify --strict "$APP"
"$APP/Contents/MacOS/MacintoshCalendar" --self-test
