# Macintosh Keyboard 1.0

Original graphite on-screen input board for local draft editing on macOS 13+. Russian 33 characters including Ё/ё, English 26, shift, Caps, digits, symbols, punctuation, space, backspace and newline. Editable draft saved within this app's preferences only (not separately encrypted); on-screen keys append, backspace removes last Unicode grapheme. Explicit Copy only; clear requires confirmation. Physical typing into own editor still works. GraphitePixelDisplay-Regular if installed, otherwise macOS monospaced fallback. No bundled private font, no replacement of system font or keyboard, no global input hook, accessibility permission, keylogging, network, automatic pasting or sending.

Build tests layout character counts and Unicode handling and renders real hidden UI in isolated synthetic preferences; clipboard unchanged in tests.
