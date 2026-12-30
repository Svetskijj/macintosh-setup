# Graphite Pixel Display
Original monospaced retro display face. 195 mapped Unicode characters, including
Latin upper/lowercase, Russian Cyrillic upper/lowercase including Ё/ё, digits,
ASCII punctuation, common currency marks (₽, €, £, ¥), typographic punctuation,
arrows and geometric symbols.

## Use
- macOS: double-click the TTF to install for the current user in Font Book, or
  use the verified copy in ~/Library/Fonts. Do not remove or replace system fonts.
  Select Graphite Pixel Display in apps with their own font chooser.
- iPhone, Watch and app-specific UI: bundle the TTF with your own app target or
  keyboard extension, register it through Apple's supported app font mechanism,
  and use its PostScript name GraphitePixelDisplay-Regular. For SwiftUI:
  `Font.custom("GraphitePixelDisplay-Regular", size: 18, relativeTo: .headline)`.
  Use for short headings, keys, badge labels, and retro clock decorations.
  Keep system-native fonts for paragraphs, medical/security text, and accessibility.
  Built-in iPhone/Watch system interface and Apple keyboard fonts are not replaced.
- Recommendation: use 14–32+ pt, with 12 pt only for short text on high-density
  screens. These outlines contain no grid-fitting hint programs, so lower
  resolutions may render with antialiasing. Body text should remain readable
  with native system fonts. Font is monochrome; color comes from host UI.
- Fixed advance 768/1024 em. Installable embedding permitted (fsType 0).

## Build and verification
All glyph rows in glyphs.json are editable binary pixel grids. '/' separates
rows, '@X' aliases character X (e.g. identical Latin/Cyrillic symbols), '^'
indicates use of the top accent row rather than the standard cap position.
The generator uses only Python standard library: `python3 build_font.py`.
No external fonts were used. `render_specimen.py` requires Pillow only.
On macOS compile/run `swiftc validate_font.swift -o validate_font &&
./validate_font GraphitePixelDisplay-Regular.ttf`. Native CoreText validated
194 required characters plus space coverage; all 195 rendered with FreeType
(nonbreaking space and plain space intentionally blank). See Specimen.png.

License: MIT, included as LICENSE.txt. Independently authored; not an Apple font.
