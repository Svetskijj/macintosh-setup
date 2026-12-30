# Macintosh Settings 1.2
Original graphite settings hub for macOS. Palette, larger text and reduced motion apply only to this application. Explicit shortcuts to official System Settings and registered Macintosh tools. No system configuration changes, account data, external network requests or extra permissions. Build checks a real hidden panel with isolated preferences and no link activation.

## 1.0.1 icon-only update
Original neutral 54-glyph pack, semantic slug settings; Resources/AppIcon.icns is included in the bundle and source build. No functional or permission change.

## 1.1 — expanded app-local preferences

Six searchable sections: appearance, accessibility, ecosystem, live read-only macOS/battery/known app availability, privacy explanation, and settings transfer. Palette (including high contrast), larger text, reduced animation, compact rows, presence badges and default startup page are real persisted settings of this application only; legacy 1.0 keys are preserved. App shortcuts require an exact bundle ID, prefer an already-running instance, and are disabled when not registered. Native System Settings verified by bundle ID. No writing other apps' preferences, reading their permissions, or claiming unsupported control. Workspace Panel exact registered local.macintosh.workspace-panel; there is no verified standalone Mac Clock, so clock controls are linked through Island/Widgets rather than an invented bundle ID.

Export JSON v1 / import preview with explicit Apply and 4 KiB strict schema; reset requires confirmation and only resets own display preferences. No notes, media, accounts or app data included. File dialog only by user click. Actual permissions of other apps unknown; open them or official macOS settings rather than infer status.

Signed build passed synthetic strict schema/persistence/search/six hidden section rendering and actual read-only OS/battery/known-app metadata check. No real file selection or app launch tests. Separate local prior version installed; neutral build independent.

## 1.2 — RU/EN localization
# RU/EN localization QA — Settings 1.2

App-local System / Russian / English selector; system uses Russian only for primary locale ru, otherwise English. Existing serialized values and preference keys unchanged. 84 translation entries (including search terms/status keys where applicable); all Cyrillic string literals in pre-test app source mapped. Stable localized status messages, search/action labels, optional assistant name remains user-supplied. Standard macOS dialog controls follow operating system locale; app-specific labels/menu titles localized. No claim of global system localization.

Synthetic hidden previews rendered both languages, visually inspected selected long text panels. Main foreground contrast and enabled action-height checks (30pt minimum where explicit), localized button labels and editable field accessibility labels; native controls remain keyboard focusable, but full macOS VoiceOver traversal / assistive-technology certification not performed. No user preferences or link read; no real clipboard or app route actions. Separate actual local variant 1.2 installed; public build verified independently.
