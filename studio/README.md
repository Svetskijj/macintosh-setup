# Macintosh Studio Native 1.3 · public source variant

A monochrome pixel-art editor and animation preview with a local image/video exporter. This edition uses **six newly drawn geometric scenes** inside `Assets/`, not Apple's built-in assets, original system extension code, proprietary images, personal wallpapers or a user's avatar. The illustrations are deterministic (see `Assets/generate_art.py`; regeneration requires Python and Pillow, but building the app does not).

## Build and run

- Apple Silicon Mac, macOS 14+, Command Line Tools or Xcode with Swift and the macOS SDK.
- Run `./Build.sh` in this directory, then open `Macintosh Studio Native.app` in Finder.
- To also exercise decoding, six palette PNGs, motion and an exported H.264 movie: run `./Build.sh --self-test`. It uses a fresh `TestExports.*` folder, not existing exports.
- The script creates the executable, copies the supplied original image assets and Info.plist, and verifies its local ad-hoc signature. It does not install a daemon or alter settings.

## Usage

1. Choose one of six scenes and the target crop (portrait iPhone or landscape Mac).
2. Pick Light, Gray or Graphite. Adjust zoom.
3. Enable animated preview and choose pan, zoom, tilt, crossfade, smooth or combined movement. Smooth preview is a 90-second loop; preview uses existing textures and native SwiftUI transforms; application activation and AppKit visibility/minimization/occlusion gate animation. Inactive windows have no animation TimelineView; exporting pauses preview.
4. Toggle clock, date, calendar and day progress. These are app-rendered local views, **not** system WidgetKit widgets. "Открыть часы" opens a small separate clock window.
5. Export the three PNG palette variants (1290×2796 portrait or 2880×1800 landscape), or a 1080×2340, 30 fps silent H.264 MOV (10/15/18/20 sec). Exports go to a new folder under `Exports/` alongside the app. Use a project directory you can write to.
6. In macOS use the official Wallpaper settings, or transfer an exported PNG to your iPhone and use Wallpaper > Add New Wallpaper.

This public scene set is independently generated. In a clean Mac self-test all six motion modes and exact loop endpoints passed, six PNGs decoded at the specified dimensions, and a 10-second 1080×2340 H.264 movie decoded all 300 frames at 30 fps. The updated public source uses the same motion plan for preview and export. The self-test does not measure live visual smoothness or comparative CPU/RSS; performance depends on device and workload. Regular MP4/MOV files cannot be installed as endlessly animated iPhone Home Screen wallpaper. Live Photo Lock Screen support is a distinct Apple feature and is not created by this program.

Sources: [macOS wallpaper settings](https://support.apple.com/guide/mac-help/choose-your-desktop-picture-mchlp3013/mac), [iPhone wallpaper](https://support.apple.com/en-gb/102638).
