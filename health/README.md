# Macintosh Health 1.3.4 · private offline check-in

A quick local self-observation diary in the same retro visual style. This is **not a medical device, diagnostic tool, score of clinical risk, or treatment recommendation**. It does not suggest medication changes or send notifications. Optional user-selected mobile HealthKit access is described below.

## Mac

Requires Apple Silicon macOS 14+ and Swift from Xcode or Command Line Tools. In this directory run `./Build.sh` (includes a synthetic self-test) and open `Macintosh Health.app` from Finder.

- Choose a mood and save: two taps. Optional energy, comfort and stress scales, generic tags and free-text notes.
- Show a history and recent check-ins; the hide control changes presentation, not security.
- Delete one entry or the journal with confirmation.
- Export manually as JSON if useful. There is no automatic cloud sync or account.

**Privacy:** real entries are written only after an explicit save action into the application's per-user Application Support directory, outside the source tree. Directory and file permissions are restricted. On mobile platforms the source requests local file protection and excludes the private folder from ordinary backup. This is not a promise of encryption on Mac: rely on your OS account protections, device lock and FileVault as appropriate. Exports are ordinary unencrypted files; keep them private and never commit them to Git. Removing the journal does not remove prior exports or system backup copies. If a data file is corrupted, the app does not silently overwrite it.

Mac v1.3.2 public build passed a clean synthetic self-test (ordinary check-ins, exact save/reload, validation, JSON, 0600, unknown schema and corrupt-data protection, linked/broken paths, post-open folder swap rejection, permissions/target unchanged and explicit deletion). This public version uses a fresh independent local journal namespace, schema v2, and does not migrate, inspect, delete or overwrite prior versions’ historical journals. Unknown schema is rejected without modifying the record. No private migration tools or data are included.

The Mac journal does not use HealthKit. Optional mobile HealthKit metrics and selected mood export are described below. No iCloud, WatchConnectivity, external API, analytics or server. It includes a test generating only synthetic data in a new temporary directory and cleaning it up. It contains no real journal history or sample exports.

## iPhone / Apple Watch companion source

The Xcode project provides SwiftUI phone and standalone watch targets via the shared `Sources/MacintoshHealth.swift`. The mobile targets require compatible iOS/watchOS SDKs and your own signing team/unique bundle ID. Open `Macintosh Health.xcodeproj`, inspect target configuration, select the device in Xcode and build through the normal signing flow. **Both unsigned generic iOS/watchOS simulator targets were compiled in Xcode 27.3.** The neutral simulator builds were neither runtime-launched nor signed. Separate local development-signed physical installations are described below. The Watch disclosure uses supported custom SwiftUI controls. The watches and phone use separate local journals; they do not sync to the Mac or each other. Do not disable device protection for installation.

If all you need is a quick check-in right now, use built-in Apple Health > Mental Wellbeing > State of Mind on iPhone, or Mindfulness > State of Mind on Watch if available. These are separate Apple features with their own data handling. This app can optionally request permission to export a specifically selected local mood only after explicit confirmation. See official [iPhone State of Mind](https://support.apple.com/en-gb/guide/iphone/iph6a6decb13/27/ios/27) and [Apple Watch State of Mind](https://support.apple.com/en-gb/guide/watch/apd7de0f5610/27/watchos/27) instructions and model/software requirements.

Version 1.2: local observational 7/30-day summaries, today count and last recorded time, missing days and optional metrics are left missing rather than inferred; history loads 20 entries at a time. No diagnosis or prediction. Public source retains fresh independent schema and generic labels.

Exact neutral source version 1.3.2 passed unsigned generic iOS and watchOS simulator SDK builds (no simulator launch); runtime UI not implied.

### 1.3.2 Apple Health (optional, mobile only)

One deliberate HealthKit permission request covers the 15 previously supported read types; after permission, select individual refresh or explicit bulk refresh. Thirteen quantity types support one-shot seven-day daily totals/means. No background read, sensor values retained, exported, or transmitted. Separate explicit confirmation on a selected mood row may request only State of Mind write permission (iOS 18+/watchOS 11+); no notes, batch export, automatic export or actual health data is included. Stable same-source sync ID limits duplicate selected writes. The local journal remains a distinct generic schema and storage namespace. Device permission is not granted by source publication; the owner must decide each system permission. Separate local physical iPhone and Watch 1.3.2 signed installations were independently verified. Runtime Health permissions were not requested and no actual data read/export was performed.

Version 1.3.4: permission review lifecycle survives temporary system sheet focus changes without retaining sensor readings; high-contrast explicit controls, exact same approved 15 read types and individually confirmed mood write only. Native approved app icons for phone/Watch/Mac. Separate local iPhone 1.3.4 installation independently verified; Watch retains confirmed 1.3.2 due unavailable link. Local Mac icon version 1.2.1 installed, generic public source variant uses 1.3.4 version. No actual health permission/data or export exercised.
