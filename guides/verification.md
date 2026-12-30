# Verification scope

Original local app work and public package verification are different. This public source-only version changes Studio art, makes build packaging self-contained, uses a separate Health journal directory with neutral preset labels, and gives Companion and Island generic project folder locations. System Care and Maintenance are separate source-only read-only utilities. No personal wallpaper/avatar, Apple system graphics, actual journal, game binary or user-specific profile is bundled.

## Public source-only native checks (Apple Silicon Mac, 2026-12-30)

All builds were run in separate temporary folders, without opening app UI, changing settings of installed apps, touching real health data, or altering live Music/volume. Local ad-hoc signing and plist checks passed.

| Component | Test result |
|---|---|
| Studio 1.3 public art variant | Clean build PASS. Original six public scenes, all motion modes and exact loop endpoints, six decoded PNGs at 1290×2796/2880×1800, decoded 10-second 1080×2340 H.264 movie / 300 frames at 30 fps. Native SwiftUI transform preview and visibility gating; no interactive performance benchmark or live UI check. |
| Island 1.5.18 public beta | Clean build and synthetic self-test: anchored notch/normal/secondary-display geometry, center-gap click-through bridge, tucked idle geometry and bounded 21-scalar retro pixel-bar history, timer, CPU tick delta/thermal status, synthetic coalesced volume/mute/route/power/network/display events, hover hysteresis/independent center date-time lane, left CPU/thermal and right battery%; compact Music icon omitted, expanded controls retained, isolated visual updates and identical-frame suppression, Music mock/seek bounds/stale-track guards/repeat/shuffle, activity priority/history and pulse, safe generic tool paths, pixel menu glyphs, synthetic RMS/energy/silence and five mocked HAL cleanup prefixes, playback-only opt-in and consent restore/clear; dormant task code removed. Actual audio input, permission prompt, real music controls and actual physical notch or menu visibility not tested. No BPM or exact beat claim. |
| Companion 1.5 public variant | Clean build PASS. Synthetic desktop mascot placement/default/persistence, drag threshold and clamp, normalized position, Reduce Motion/visibility/occlusion animation policy, local timer reaction, optional generic external atlas/fallback pose timing, Focus/trash default-off and synthetic transitions, public exact tool/folder locators, local clock, countdown, preference persistence, unavailable app handling, link validation and mock Music progress/allowed command. No app/network launch, volume changes, personal art or visual desktop check during public test. |
| Health 1.3.2 public variant | Clean build PASS. Fresh generic schema v2 in distinct journal namespace. Synthetic ordinary check-ins and notes, exact reload/export, validation, unknown schema without overwrite, permissions 0600, linked/broken paths, post-open path swap rejection, deletion and corrupt-data protection; no migration tools or real records touched. |
| Maintenance 1.2 | Clean build PASS; local system metadata, uptime formatting, known SHA-256 vector, expected checksum validation, seven fixed native UI targets. No live file selected or maintenance initiated. |
| System Care 1.4 | Clean build PASS; real public aggregate CPU/RAM/volume/thermal/battery sample; synthetic cache aggregate, broad-root and symlink rejection, bounded scan, synthetic leftovers. Single subscription-driven timer, adaptive active/inactive intervals and bounded CLI retry. Own BuildCache strict synthetic preview/fingerprint/revalidation; rejects unknown/stale/partial/symlink/hardlink. No real Trash action, live user caches or controlled benchmark. |
| Macintosh Widgets 1.0 | Clean build/sign/self-test PASS; hidden real dashboard render, synthetic CPU delta and missing data, clock default off; no links opened or actual desktop placement verified. |
| Macintosh Camera 1.1 | Clean native build/sign and hidden inert preview PASS; no device discovery, permission request, session start or photo capture. |
| Macintosh Settings 1.0 | Clean native build/sign and hidden panel PASS; isolated preferences, fixed native routes, no system settings changes. |
| Mobile Companion 0.13 | PASS synthetic timer and explicit/real-state pet pose assertions; exact neutral iPhone/Watch simulator SDK and extension builds PASS. Local optional widget frame decoded pixel equality verified; no private art in neutral source. Separate signed iPhone 0.8 install independently verified; Watch 0.8 signed build passed but transport install failed, retains last verified 0.6.1; no simulator runtime launch or visual widget/Live Activity/complication placement guarantee. |
| iOS/watchOS Health and System Care source | Unsigned generic iOS/watchOS simulator SDK builds PASS (Xcode 27.3); not signed, installed, launched in simulator or tested on physical devices. |

Technical self-tests do not prove complete workflow behavior on every macOS version, device or screen. We did not open the public build's UI in the native test. Some original local app UIs were exercised during development; public builds and the latest System Care UI were not opened during native self-tests. Actual execution on other devices remains to be verified by users. Studio's toolchain emitted AVFoundation deprecation warnings, not build failures.

## Portable checks

The source-only package was checked for private path/email/credential patterns, personal names, individualized medical presets or artifacts, and references to proprietary system artwork. All binary files included are one original Graphite Pixel Display TTF, six original Studio scene PNGs, 58 original 32×32 Pixel Icons source glyph PNGs, and selected native PNG/ICNS derivatives of these glyphs; there are no executable bundles, game binaries, health logs or private configuration exports. PNG images decode; each Pixel Icons glyph passes CRC, 32×32 RGB, exact two-color palette, distinct raw-pixel hash and index correspondence. Generator Python AST parses, original generated assets were verified separately; unneeded previews and private mascot artwork are excluded. Selected native AppIcon derivatives are approved originals. Pillow regeneration on Mac was not tested. Plists parse, shell scripts pass `bash -n`; the synthetic frame stats and config-backup helpers pass seven Python tests.

Reproduce with:
```bash
python3 gaming/scripts/frame_stats.py gaming/examples/synthetic_frames.csv
python3 -m unittest discover -s gaming/scripts -p 'test_*.py'
```

On a compatible Mac:
- `studio/Build.sh --self-test`; then open the app yourself to inspect the six scenes, clock, theme and export.
- `island/build.sh`; check the status-icon Show/Hide, expand/collapse, timer and clock. Enable optional Music only if you wish to grant Automation. Experimental energy waves require a separate explicit opt-in and macOS system audio approval; no actual audio tested in public build. Check notch and Spaces on your own Mac; do not infer fullscreen behavior.
- `companion/build.sh`; test app folder selection and open only the desired linked component. Opt in separately to Music/sound.
- `health/Build.sh`; confirm empty default public journal. For UI dry runs use `--demo`; never test with actual health entries.
- `system-care/Build.sh`; self-test uses aggregate system facts and synthetic caches. Do not select real cache folders as automated test data.
- `maintenance/build.sh`; self-test verifies a known synthetic hash and safe system facts, without running maintenance or selecting personal files.
- Open the appropriate one of the three Xcode mobile projects only with compatible installed SDK and your own signing team; choose a fresh development bundle identifier. Verify separately on the devices.

No public build is distributed as a notarized or official Apple product. This package is source-only.

- Maintenance 1.2 and Toolbox 1.1 neutral native clean builds, synthetic tests and hidden rendering PASS. Toolbox shared iOS/Watch source executable SDK compilation PASS, not a stand-alone mobile package. Mobile 0.8 integrated Toolbox core and strict route tests + both exact neutral unsigned simulator SDK builds PASS.

Earlier verified update: Health 1.3.2 on iPhone and Watch, single explicit read permission request for 15 supported HealthKit metrics with individual/bulk refresh and 13 seven-day quantity charts and separately confirmed export of only selected mood check-in; no actual Health permissions/data access or export tested. Toolbox 1.1 Mac supports explicit file note interchange with preview and append/replace; Mobile 0.10 supports explicit local file interchange, no automatic sync.

Final exact neutral Health 1.3.2 Mac synthetic tests, mobile unsigned generic SDK builds, and synthetic mood export identity/sleep interval tests passed. No actual Health data read or write, permission request, or UI runtime. Toolbox 1.1 local note format, malformed UTF-8/size rejection and hidden synthetic preview tests passed.

Health 1.3.2 exact neutral Mac build/synthetic tests and both simulator SDK builds passed; synthetic consolidated read-only allowlist, unsupported exclusion, identifier deduplication, seven-day chart zero/missing-day handling, mood export identity and sleep clipping were verified. Separate physical iPhone and Watch 1.3.2 installations independently confirmed; no app launch, actual health permission/data read/write or chart runtime tested.

Final exact neutral Mobile0.10 iPhone and Watch simulator SDK builds PASS; camera generation-gate, timer/route, file format, and 256 deterministic playground game tests passed. No runtime camera permission, actual capture, actual gameplay or personal note access. Physical iPhone 0.12 independently confirmed installed; Watch last confirmed 0.11. Companion1.5 public bounded roaming/memory-game test PASS. Camera1.1/Settings1.0 public hidden inert tests PASS.

Mac Camera1.1/Photos1.0 clean neutral native build and hidden inert/synthetic image tests passed. Calendar1.0/Reminders1.0 exact neutral build and synthetic date/draft tests passed, with no EventKit initialization in tests. Exact Mobile0.10 neutral generic simulator SDK builds/checks passed, no camera/microphone/Photos/EventKit permission or real data access.

Mobile 0.11 exact neutral iPhone/Watch simulator SDK builds, embedded keyboard target metadata and synthetic key-model tests PASS. RequestsOpenAccess=false, only direct insert/delete/next input mode, no history/document context. Original font SHA/License matches app, Watch and keyboard. Physical signed iPhone/Watch 0.11 installations independently confirmed; user has not enabled custom keyboard and actual typing/runtime was not tested. No global keyboard replacement on Mac/Watch. Clean neutral Communications1.0, Bro1.0, Mac Keyboard1.1 build and hidden synthetic tests PASS; no actual links opened, accounts accessed, clipboard writes or messages sent.

Exact neutral Mobile 0.12 iPhone/Watch simulator SDK builds, pure keyboard explicit tabs/proportional controls/active states and Bro exact URL allowlist/draft-limit tests PASS. Mac Keyboard1.1 exact neutral six hidden layout render and Unicode tests PASS; no global input or clipboard. Signed iPhone0.12 installation verified, Watch retains verified0.11; no actual typing, keyboard enabling, chat route/open/send or UI runtime.

Final icon revision: neutral Mobile 0.13, Health 1.3.4 and Care 1.4.1 exact generic iOS/watchOS simulator SDK builds PASS; native 1024 AppIcon assets independently verified in compiled payloads. Signed physical iPhone versions 0.13, 1.3.4, 1.4.1 independently confirmed; Watch remains 0.11, 1.3.2, 1.4 respectively due disconnected transport. Mac neutral icon builds and synthetic tests PASS for Bro 1.0.1, Communications 1.0.2, Photos 1.0.1, Settings 1.0.1, Keyboard 1.1.1, Maintenance 1.2.1, Widgets 1.0.1, Health and Care; icon payloads match original pack. Mac local Health 1.2.1 icon-only and Care 1.4.1 installed. No actual health permission/data access, typing, system UI changes, or visual Springboard/Dock/Watch placement test.

Mobile 0.14: exact neutral iOS/watchOS simulator SDK builds and synthetic timer/pose, route allowlist and local calendar midnight/DST tests PASS. Signed physical iPhone app/widgets/keyboard version 0.14, unchanged identifiers and exact entitlements, valid profiles, independently verified installation. Watch disconnected; last verified 0.11 retained. No actual widget placement, Lock Screen rendering or runtime tested.
