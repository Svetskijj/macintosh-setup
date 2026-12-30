# Macintosh Bro 1.0.1

Original compact graphite draft pad for quick conversation replies. Buttons fill an editable draft; user can copy, open the real ChatGPT Dot thread and paste/send themselves. No fictional incoming replies, account access, tokens, automatic sending or direct backend. User's ChatGPT link is entered in local app preferences only, validated for HTTPS chatgpt.com/dots with id and message_id query parameters. The neutral source and built app contain no configured link or personal ID. Draft and route stored in local preferences only (not separately encrypted). Shared portable BroCore.swift has route validation, quick replies, draft validation; can be reused on iOS/Watch with official openURL and user-configured destination. Simulator/device mobile UI not included in this Mac build.
Self-test uses synthetic link and separate isolated state; no external route opened, clipboard changed or messages sent.

Icon-only 1.0.1: native CFBundleIconFile and AppIcon.icns match the original public pixel pack resource Mac-ICNS/chatgpt-bro.icns. Local signed installation verified; no visual Dock refresh is implied.

Native AppIcon revision: the bundled ICNS is derived from original project pixel art; a clean native build verified the resource payload. No system icon replacement.
