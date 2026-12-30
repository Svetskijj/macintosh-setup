# Macintosh Communications 1.0.2

Original graphite offline draft desk and selected transcript viewer. The app does not connect to messaging accounts, send messages automatically, or read installed chat histories. Import explicitly selected UTF-8 TXT or neutral JSON v1, max 1 MiB and 1000 JSON records; transcript kept in memory, not persisted. Example schema: {"schemaVersion":1,"messages":[{"sender":"Example","text":"Hello","timestamp":"optional"}]}. Search within the opened copy; close it at any time.

Local draft stored only in this app's preferences (no separate encryption), up to 20k chars. Monospace/system font and larger text affect this editor only. Symbol buttons append in this editor; no system keyboard extension or global input hook. Copy, Save TXT and native ShareLink are explicit actions; user decides destination/recipient and sends separately. Clear requires confirmation. Official registered Telegram/WhatsApp/Messages/Mail launch links only, no account access.

## Integration roadmap (not implemented)
- Telegram TDLib is the official open-source third-party client library: https://core.telegram.org/tdlib. A separately built client could use registered developer configuration and user-driven authentication, native secure storage, explicit send controls and locally scoped transcript access. No user credentials or tokens requested here.
- WhatsApp Cloud API is a business platform, not a way to skin the user's personal account: https://developers.facebook.com/documentation/business-messaging/whatsapp/about-the-platform. No private reverse engineering or account session import.
- Apple Messages framework exposes extensions and user-controlled composition, not a general Mac iMessage transcript client: https://developer.apple.com/documentation/messages. Do not query the private Messages database.
- Mail can later use explicit user-authorized connector or native compose; not connected here.

Build runs synthetic format/size plus hidden actual panel test with isolated synthetic preferences, without launching links or accessing chat accounts.

Icon-only 1.0.2: native CFBundleIconFile and AppIcon.icns match the original public pixel pack resource communications.icns. Local signed installation verified; no visual Dock refresh is implied.

Native AppIcon revision: the bundled ICNS is derived from original project pixel art; a clean native build verified the resource payload. No system icon replacement.
