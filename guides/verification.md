# Verification scope

Original local app work and public package verification are different. This public source-only version changes Studio art, makes build packaging self-contained, uses a separate Health journal directory with neutral preset labels, and gives Companion and Island generic project folder locations. System Care and Maintenance are separate source-only read-only utilities. No personal wallpaper/avatar, Apple system graphics, actual journal, game binary or user-specific profile is bundled.

## Public source-only native checks (Apple Silicon Mac, 2026-12-30)

All builds were run in separate temporary folders, without opening app UI, changing settings of installed apps, touching real health data, or altering live Music/volume. Local ad-hoc signing and plist checks passed.

| Component | Test result |
|---|---|
| Studio 1.2 public art variant | Clean build PASS. All six modes and exact loop endpoints; six decoded PNGs at 1290×2796/2880×1800; 1080×2340 H.264 movie of 10.0 s, 300 decoded frames at 30 fps; median adjacent difference 0.03142, max 0.04960, loop seam 0.03405. |
| Island 1.4.2 | Clean build PASS. Anchored geometry, side clock, timer, synthetic Music metadata/progress, allowed actions/seek bounds/stale-track guards/repeat/shuffle, activity priority/history, generic System Care path mapping, original pixel menu glyphs/preferences, manual tracker and persisted toggles. Actual live Music control and exact menu-bar position/visibility not separately verified; system clock remains present. |
| Companion 1.0 public variant | Clean build PASS. Local clock, countdown, preference persistence, unavailable app handling, link validation, mock Music progress/allowed command; no app/network launch or volume changes during test. |
| Health 1.0.1 public variant | Clean build PASS. Synthetic check-in/episode, validation, reload, JSON export, permissions 0600, deletion and corrupt-data protection; no real records touched. |
| Maintenance 1.0 | Clean build PASS; local system metadata, uptime formatting, known SHA-256 vector, expected checksum validation, seven fixed native UI targets. No live file selected or maintenance initiated. |
| System Care 1.0 | Clean build PASS; real public aggregate CPU/RAM/volume/thermal/battery sample; synthetic cache aggregate, broad-root and symlink rejection, bounded scan, synthetic leftovers. No live user caches inspected. |
| iOS/watchOS Health and System Care source | Present; not compiled, signed, installed or tested on companion devices. |

Technical self-tests do not prove complete workflow behavior on every macOS version, device or screen. We did not open the public build's UI in the native test. Some original local app UIs were exercised during development; public builds and the latest System Care UI were not opened during native self-tests. Actual execution on other devices remains to be verified by users. Studio's toolchain emitted AVFoundation deprecation warnings, not build failures.

## Portable checks

The source-only package was checked for private path/email/credential patterns, personal names, individualized medical presets or artifacts, and references to proprietary system artwork. All binary files included are six new original PNGs; there are no executable bundles, game binaries, health logs or private configuration exports. PNG images decode; plists parse, shell scripts pass `bash -n`; the synthetic frame stats and config-backup helpers pass seven Python tests.

Reproduce with:
```bash
python3 gaming/scripts/frame_stats.py gaming/examples/synthetic_frames.csv
python3 -m unittest discover -s gaming/scripts -p 'test_*.py'
```

On a compatible Mac:
- `studio/Build.sh --self-test`; then open the app yourself to inspect the six scenes, clock, theme and export.
- `island/build.sh`; check the status-icon Show/Hide, expand/collapse, timer and clock. Enable optional Music only if you wish to grant Automation. Check Spaces on your own Mac; do not infer fullscreen behavior.
- `companion/build.sh`; test app folder selection and open only the desired linked component. Opt in separately to Music/sound.
- `health/Build.sh`; confirm empty default public journal. For UI dry runs use `--demo`; never test with actual health entries.
- `system-care/Build.sh`; self-test uses aggregate system facts and synthetic caches. Do not select real cache folders as automated test data.
- `maintenance/build.sh`; self-test verifies a known synthetic hash and safe system facts, without running maintenance or selecting personal files.
- Open either Xcode mobile project only with compatible installed SDK and your own signing team; choose a fresh development bundle identifier. Verify separately on the devices.

No public build is distributed as a notarized or official Apple product. This package is source-only.
