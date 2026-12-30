# Cross-device compatibility — staged design, no cloud sync

The utilities use a consistent graphite pixel design and equivalent local controls on macOS, iPhone and Watch. Current Mobile Companion targets are separate apps: the Watch target is intentionally standalone. The existing timer and its own Live Activity operate independently on each device. There is no remote control of Apple system apps, no device discovery or pairing changes, and no background data exchange.

## Safe next steps
1. Keep common, explicitly selected timer presets, local display preferences and the same accessibility labels. The app's own macintoshcompanion and macintoshwatch deep links point to its own timer/tools only.
2. Embed a shared local Toolbox in the existing Mobile Companion rather than consume an additional Personal Team app slot. Keep notes local; they must never be in a transfer payload.
3. For an optional later **user-initiated** sync, consider a companion-paired WatchConnectivity architecture. It requires actual companion configuration and physical device testing; current standalone Watch structure does not establish that it is possible without restructuring. Use a short allowlisted payload: schema version, focus/break mode, remaining seconds, display preference. Deny malformed/expired data, present a conflict and ask before overwriting an active timer. A missing network path must not fabricate status. Never include a journal, note, user identifier, credentials, actual health metrics or other private data.
4. For macOS/iPhone Handoff, official Apple documentation requires the apps to share a developer Team ID and declare activity types; the current local macOS ad-hoc builds do not meet that requirement. No Team registration, Handoff activation, iCloud container or entitlement changes are part of this source stage.

Official Apple documentation:
- [Transferring data with Watch Connectivity](https://developer.apple.com/documentation/watchconnectivity/transferring-data-with-watch-connectivity)
- [Implementing Handoff in Your App](https://developer.apple.com/documentation/foundation/implementing-handoff-in-your-app)
- [Developer account and Personal Team limitations](https://developer.apple.com/help/account/basics/about-your-developer-account)

This is a proposal, not a feature claim. Actual pairing/transport, permission, signing, conflict handling and device runtime would need verification before delivery.
