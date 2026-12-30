#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
APP="Happy Mac Companion.app"
mkdir -p "$APP/Contents/MacOS"
cp Info.plist "$APP/Contents/Info.plist"
mkdir -p "$APP/Contents/Resources"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
xcrun swiftc -O -target "$(uname -m)-apple-macos13.0" -framework AppKit -framework SwiftUI -framework CoreAudio -framework IOKit -framework Network -framework Intents -framework ImageIO -framework CoreServices Sources/main.swift Sources/PetAnimation.swift Sources/SeasonalCore.swift Sources/SeasonalView.swift Sources/SeasonalReactions.swift Sources/SeasonalTests.swift Sources/SeasonalPreview.swift Sources/ChargingClock.swift -o "$APP/Contents/MacOS/HappyMacCompanion"
codesign --force --sign - "$APP"
plutil -lint "$APP/Contents/Info.plist"
"$APP/Contents/MacOS/HappyMacCompanion" --self-test
