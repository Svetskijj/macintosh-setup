# Macintosh Assistant 1.2

Original compact graphite draft pad for quick conversation replies. Buttons fill an editable draft; user can copy, open the real ChatGPT Dot thread and paste/send themselves. No fictional incoming replies, account access, tokens, automatic sending or direct backend. User's ChatGPT link is entered in local app preferences only, validated for HTTPS chatgpt.com/dots with id and message_id query parameters. The neutral source and built app contain no configured link or personal ID. Draft and route stored in local preferences only (not separately encrypted). Shared portable BroCore.swift has route validation, quick replies, draft validation; can be reused on iOS/Watch with official openURL and user-configured destination. Simulator/device mobile UI not included in this Mac build.
Self-test uses synthetic link and separate isolated state; no external route opened, clipboard changed or messages sent.

## 1.0.1 icon-only update
Original neutral 54-glyph pack, semantic slug chatgpt-bro; Resources/AppIcon.icns is included in the bundle and source build. No functional or permission change.

## 1.1 — optional Assistant
User-facing default is “Ассистент,” display name configurable per installation (1–32 characters, no control characters). The optional module may be hidden/re-enabled, with all local data retained; no account or external action on hiding. Existing internal bundle ID and preference keys broDraftV1, broChatLinkV1 remain for local upgrades. Fresh installations have a blank link and draft; never package preferences. Link accepted only for the existing verified official HTTPS chatgpt.com/dots route pattern (validated ID and message_id); no arbitrary hosts or credentials. Actual assistant/backend remains user's ChatGPT, not a local fake chat. Copy/open explicitly, user sends themselves. Generic icon unchanged. Synthetic blank, configured/custom name, hidden/re-enabled views all rendered in separate temporary preferences; no actual link read or opened. Separate local prior version installed; neutral build independent.

## 1.2 — RU/EN localization
# RU/EN localization QA — Bro 1.2

App-local System / Russian / English selector; system uses Russian only for primary locale ru, otherwise English. Existing serialized values and preference keys unchanged. 45 translation entries (including search terms/status keys where applicable); all Cyrillic string literals in pre-test app source mapped. Stable localized status messages, search/action labels, optional assistant name remains user-supplied. Standard macOS dialog controls follow operating system locale; app-specific labels/menu titles localized. No claim of global system localization.

Synthetic hidden previews rendered both languages, visually inspected selected long text panels. Main foreground contrast and enabled action-height checks (30pt minimum where explicit), localized button labels and editable field accessibility labels; native controls remain keyboard focusable, but full macOS VoiceOver traversal / assistive-technology certification not performed. No user preferences or link read; no real clipboard or app route actions. Separate actual local variant 1.2 installed; public build verified independently.
