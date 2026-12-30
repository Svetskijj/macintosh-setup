# Macintosh Settings 1.1
Original graphite settings hub for macOS. Palette, larger text and reduced motion apply only to this application. Explicit shortcuts to official System Settings and registered Macintosh tools. No system configuration changes, account data, external network requests or extra permissions. Build checks a real hidden panel with isolated preferences and no link activation.

## 1.0.1 icon-only update
Original neutral 54-glyph pack, semantic slug settings; Resources/AppIcon.icns is included in the bundle and source build. No functional or permission change.

## 1.1 — expanded app-local preferences

Six searchable sections: appearance, accessibility, ecosystem, live read-only macOS/battery/known app availability, privacy explanation, and settings transfer. Palette (including high contrast), larger text, reduced animation, compact rows, presence badges and default startup page are real persisted settings of this application only; legacy 1.0 keys are preserved. App shortcuts require an exact bundle ID, prefer an already-running instance, and are disabled when not registered. Native System Settings verified by bundle ID. No writing other apps' preferences, reading their permissions, or claiming unsupported control. Workspace Panel exact registered local.macintosh.workspace-panel; there is no verified standalone Mac Clock, so clock controls are linked through Island/Widgets rather than an invented bundle ID.

Export JSON v1 / import preview with explicit Apply and 4 KiB strict schema; reset requires confirmation and only resets own display preferences. No notes, media, accounts or app data included. File dialog only by user click. Actual permissions of other apps unknown; open them or official macOS settings rather than infer status.

Signed build passed synthetic strict schema/persistence/search/six hidden section rendering and actual read-only OS/battery/known-app metadata check. No real file selection or app launch tests. Separate actual local variant 1.1 installed; neutral build verification is independent.
