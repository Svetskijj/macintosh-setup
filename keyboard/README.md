# Macintosh Keyboard 1.1.1

Original graphite on-screen input board for local draft editing on macOS 13+. Russian 33 characters including Ё/ё, English 26, shift, Caps, digits, symbols, punctuation, space, backspace and newline. Editable draft saved within this app's preferences only (not separately encrypted); on-screen keys append, backspace removes last Unicode grapheme. Explicit Copy only; clear requires confirmation. Physical typing into own editor still works. GraphitePixelDisplay-Regular if installed, otherwise macOS monospaced fallback. No bundled private font, no replacement of system font or keyboard, no global input hook, accessibility permission, keylogging, network, automatic pasting or sending.

Build tests layout character counts and Unicode handling and renders real hidden UI in isolated synthetic preferences; clipboard unchanged in tests.

## 1.1 — ergonomics
Aligned to the original iPhone graphite keyboard: 0.09 background, 0.22 character caps, darker function caps, 0.43 selected controls, pixel characters and monospaced function labels. Russian row layout including ё and English, permanent visible tabs РУС / ENG / 123 / #+=, dedicated number and symbol pages, Shift/backspace on third row and wide space. Larger 43pt key height, optional 54pt larger-key mode persisted locally. No system input interception.

Icon-only 1.1.1: native CFBundleIconFile and AppIcon.icns match the original public pixel pack resource keyboard.icns. Local signed installation verified; no visual Dock refresh is implied.

Native AppIcon revision: the bundled ICNS is derived from original project pixel art; a clean native build verified the resource payload. No system icon replacement.
