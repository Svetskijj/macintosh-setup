# Macintosh Setup · retro graphite

A source-only collection of independent, local utilities and a practical setup guide inspired by classic monochrome computer interfaces. It does not replace macOS, iOS or watchOS components, and is not affiliated with Apple, any game publisher, or the authors of upstream compatibility tools.

[Русская версия с пошаговыми инструкциями](README.ru.md).

## What's included / Состав

| Component | Purpose | Status |
|---|---|---|
| [Macintosh Device Workbench](device-workbench/README.md) | Explicit own paired-device development readiness/version inspection and separately confirmed launch of three fixed own iPhone app IDs via official Xcode devicectl | v1.0 macOS source; mock-only tests and inert synthetic render passed; no physical launch tested |
| [Macintosh Workspace Panel](workspace-panel/README.md) | Own movable graphite launcher panel, six categories, local reviewed Finder aliases and HTTPS weblocs with exact target revalidation | v1.2 macOS source; neutral build/self-test and disabled synthetic render passed |
| [Macintosh Studio Native](studio/README.md) | Generate original pixel backgrounds, seamless moving previews, PNG/MOV exports and a desktop clock | Native macOS source, v1.3 public-art variant, self-test passed |
| [Macintosh Island](island/README.md) | Floating capsule, independent centered date/time, pixel menu clock, CPU/battery/thermal, timer and read-only local system activity, optional Music seek/shuffle/repeat, experimental opt-in 21 monochrome Music energy bars (no exact beat/BPM), local tool actions | macOS source, v1.5.18 public beta, optional; stable 1.4.2 in Git history |
| [Happy Mac Companion](companion/README.md) | Small movable desktop mascot with original fallback art, show/hide status menu, local reactions, control panel, quick launchers, timer, optional current Music and audio controls | macOS source v1.8 |
| [Macintosh Health](health/README.md) | Private two-tap check-in and subjective journal | Mac v1.3.4 public fresh-schema build/self-test passed; unsigned iPhone/Watch simulator SDK builds passed |
| [Macintosh System Care](system-care/README.md) | Live public-system metrics and bounded read-only cache/leftover previews and separately confirmed own compiler BuildCache move to Trash | Mac v1.4.1 clean source build/self-test; unsigned iPhone/Watch simulator SDK builds passed |
| [Macintosh Maintenance](maintenance/README.md) | Local system facts, manual maintenance guides, native tool shortcuts and SHA-256 for one selected file | macOS source, v1.2.1 clean source build/self-test |
| [Macintosh Widgets](widgets/README.md) | Graphite desktop panel, aggregate CPU/battery, optional retro clock (off by default), explicit quick links | macOS source v1.0.2; own local panel, not system WidgetKit replacement |
| [Macintosh Toolbox](toolbox/README.md) | Compact calculator, unit converter, monotonic stopwatch/countdown, local scratchpad and calendar; Mac plus shared iPhone/Watch SwiftUI source | v1.1 macOS source; mobile executable SDK compilation only, not a packaged or installed app |
| [Macintosh Camera](camera/README.md) | Explicit foreground camera preview, still capture and video with optional microphone, user-chosen local save | macOS v1.1; no camera/microphone permission/runtime capture tested |
| [Macintosh Settings](settings/README.md) | Local app appearance preferences, explicit native Settings and public-app launchers | macOS v1.2, no system settings modifications |
| [Macintosh Photos](photos/README.md) | Explicitly selected local image files, preview/rotate/crop and export copy | macOS v1.0.1; no library scan |
| [Macintosh Calendar](calendar/README.md) | Explicit chosen-month EventKit agenda, no background data | macOS v1.0; synthetic date math only |
| [Macintosh Reminders](reminders/README.md) | Explicit selected-list EventKit reminders, confirmed create/rename/complete/reopen | macOS v1.0; synthetic draft tests only |
| [Macintosh Communications](communications/README.md) | Local drafts and explicit official registered app links | macOS v1.0.2; no messaging backend, account login or automatic send |
| [Macintosh Assistant](bro/README.md) | Local quick reply drafts and validated user-configurable link to the real ChatGPT Dot thread | macOS v1.2; optional, no direct API or automatic send; no actual link included |
| [Graphite Pixel Display](mobile-companion/FontSource/README.md) | Original monospaced pixel font, editable grid source and MIT license | Local app font resource, no system font replacement |
| [Macintosh Keyboard](keyboard/README.md) | Local on-screen Mac draft keyboard, RU/EN and explicit copy | macOS v1.1.1; no system keyboard replacement or global input hook |
| [Mobile Companion](mobile-companion/README.md) | Local mascot with original neutral fallback, focus/break timer, own Live Activity in iPhone Dynamic Island with native progress, real remaining-time segmented iPhone/Watch timer, foreground battery/network-path status and launcher complication | v0.24 source-only; neutral generic simulator SDK builds and synthetic core tests passed; separate physical 0.24 build 21 installation verified (iPhone and Watch) |
| [Pixel Icons](pixel-icons/README.md) | 58 original 32 px graphite/silver glyphs and a Python/Pillow generator; safe Shortcuts/Finder launcher guide | Source only, 58 decoded/palette/uniqueness checks passed |
| [Pet setup](guides/pet.md) | Generic Work/Dot pet setup guide; no personal animated artwork | Manual walkthrough |
| [System setup](guides/setup.md) | Official ways to style Mac, iPhone, Apple Watch and apps | Manual walkthrough |
| [Gaming on Mac](gaming/README.md) | Compatibility and performance guide, anonymous case notes, safe measurement scripts | Documentation and reconstructed helpers; not a distribution of games or full ports |

The native apps require a Mac and Apple development tooling. None is distributed here as a prebuilt executable, installer or signed App Store app. Island beta is optional; the Music audio feature is off by default and requires explicit opt-in and system authorization. No app installation changes system protections; no root privileges, jailbreak, DRM bypass or private account data is part of this project.

## Быстрый старт

1. Download or clone this repository into a writable folder on an Apple Silicon Mac. Keep personal notes, account data, health exports and game saves outside the repository.
2. Install Xcode Command Line Tools through Apple's standard installer (`xcode-select --install` if missing).
3. From Terminal, use the relevant build script:

```bash
cd studio && ./Build.sh
# or, separately from the repository root:
cd island && ./build.sh # optional experimental beta
# or:
cd health && ./Build.sh
# or:
cd companion && ./build.sh
# or:
cd system-care && ./Build.sh
# or:
cd maintenance && ./build.sh
```

Open the respective generated `.app` from Finder. These apps use local ad-hoc signing; do not disable Gatekeeper or change security policy. If Xcode, the required SDK or the required permissions are missing, use the documented configuration-only alternative.

Pixel Icons includes 58 newly drawn, generic semantic glyphs, not official app logos or a list of installed personal apps. Selected native AppIcon PNG/ICNS derivatives are included; other sizes can be generated locally with Python/Pillow. Studio includes newly generated, non-system original geometric artwork, not the Apple Macintosh wallpaper or a personal avatar. The public variant has intentionally different artwork from one-off local experiments. Island and Health do not need that artwork. Apple’s built-in wallpaper remains in the operating system.

## Verification

The source-only public versions of the Mac utilities were compiled in separate temporary folders on an Apple Silicon Mac and passed their synthetic self-tests; no live app UI, actual music, actual user caches or actual health data was used in these rebuilds. Studio uses new original scenes, Health has generalized preset labels and a separate data folder, Companion and Island use generic source-tree locators. Island beta removes legacy tasks; synthetic signal and teardown tests do not test real audio or system permission. System Care diagnostics and Maintenance remain read-only; Care 1.4 offers a separate strictly scoped confirmation-based move of our own compiler BuildCache to Trash, never general cache cleanup. Tests use synthetic fixtures only. See each component’s verification and reproduce the Mac tests locally. A portable audit can check package contents, plist syntax, shell and Python syntax, original asset decoding and synthetic benchmark helper behavior without macOS. iPhone and watchOS Health/System Care/Mobile Companion source targets were compiled unsigned against generic simulator SDKs in Xcode 27.3; no simulator runtime launch or signing of these neutral builds. Separately, a local Mobile Companion 0.21 build with its optional owner-supplied art was development-signed and its exact iPhone 0.21 installation independently verified; Watch retains last verified 0.11; runtime UI and widget placement remain unverified. Separate development-signed Health 1.3.4 and System Care 1.4.1 iPhone installations were independently verified; Watch retains last verified Health 1.3.2 and Care 1.4. Native icon payloads were verified; actual Springboard/Dock appearance was not separately observed. Personalized wallpapers and private artwork are not included. This repository distributes source only, not a released/installed mobile app. Mobile Companion uses supported ActivityKit/WidgetKit APIs, two independent timer modes, local Toolbox, device state, own settings, foreground still camera and video with optional microphone and selected-image gallery (iPhone only), explicit Calendar/Reminders modules, and three local mini-games; no system-wide Island replacement, remote tracking or cross-device timer sync.

See [verification notes](guides/verification.md) and each component guide for boundaries. Do not copy actual journal exports, game files, screenshots of private accounts, or identity-bearing backups into a fork. All upstream services and marks belong to their respective owners; use only the resources you are licensed to use.

The maintenance utilities do not replace Mole, OnyX or Ghost Buster; they deliberately do not clean general caches, repair, remove apps, clear cookies, kill processes or change system security. Care 1.4 can only move our three known compiler BuildCache folders to Trash after explicit preview/confirmation/revalidation. Keep existing tools if you use their additional functions. See the [complete verification scope](guides/verification.md).

Cross-device architecture and scope: [compatibility proposal](guides/cross-device.md). No automatic transfer or cloud sync has been activated. The separate Toolbox is only compiled for mobile SDKs; its corresponding tools are integrated into existing Mobile Companion without a fourth app ID. Exact iPhone 0.12 update independently verified, Watch retains prior verified 0.11 due disconnected link.

Latest local verified update: Health 1.3.2 on iPhone and Watch, single explicit read permission request for 15 supported HealthKit metrics with individual/bulk refresh and 13 seven-day quantity charts and separately confirmed export of only selected mood check-in; no actual Health permissions/data access or export tested. Toolbox 1.1 Mac supports explicit file note interchange with preview and append/replace; Mobile 0.10 iPhone also supports explicit compatible local note file interchange; no automatic sync.

Mobile 0.10 and neutral desktop Companion1.5, Camera1.1, Settings1.0, Photos1.0, Calendar1.0 and Reminders1.0 were built and tested independently. Camera 1.1 includes explicit local video and optional microphone. Mobile Photos uses explicit system selection only, not library enumeration. EventKit technically requests full access but the interface limits reads/changes to deliberate choices and confirmations; Watch is read-only. No runtime permission, real camera/video capture, Photos media selection, EventKit data, gameplay or note file actions were exercised. Mobile note interchange uses deliberate local file selection, no automatic sync.

Mobile0.11 includes an original app-bundled Graphite Pixel Display font (MIT license and editable source), a new iPhone-only offline RU/EN keyboard extension with RequestsOpenAccess=false and no document-context reads, input storage, clipboard or network, plus a local Tools widget. The user must manually add the keyboard in iOS Settings; full access stays off. Secure fields and app restrictions remain native. No typing or activation was tested. Watch app-level font only, no keyboard extension. Separate Mac Keyboard is a local draft board, not system input replacement. Communications and Bro are local draft/official-link launchers only, no messenger account access, actual thread route, direct send, login or backend.

Mobile 0.12 adds explicit RU/EN/123/#+= tabs, stock-like weighted keycaps, accessible high-contrast active shift/caps, and a local Bro draft pad with blank user-configurable strictly allowlisted ChatGPT link. iPhone offers explicit Copy/Open; Watch user-directed link only if supported. No actual messaging login, route, send, input context, storage of typed text or automatic copy. Mac Keyboard1.1 source alignment and larger control keys synthetic tests passed. iPhone 0.12 physical install independently verified; Watch 0.11 remains last verified because link was unavailable. No keyboard enabling, actual typing or visual runtime tested.

Mobile 0.14 adds four supported Lock Screen and Watch accessory widgets: Macintosh Timer, Macintosh Calendar, Macintosh Tools and Happy Mac. Date entries follow local calendar-day boundaries; launchers open only their own module. Actual timer Live Activity is unchanged. Widget placement is user-controlled; no physical placement or Watch runtime verified.

Mobile 0.15 upgrades the existing Calendar / Month widget to a full month grid and large original pixel clock snapshot in medium and large Home Screen sizes. Compact Lock Screen remains. Optional own timer-end alerts are off by default, scheduled only after explicit native permission and actual timer start; no live alerts tested. Companion 1.5.2 adds own dismissible local notification cards (not system alerts), filtered to distinct pet events and verified in a hidden synthetic rendering.

Mobile 0.16 adds a foreground Graphite Clock and separate Macintosh Clock widget in existing extensions. Native currentDate API on iOS 18/watchOS 11 or later; labelled 15-minute snapshots on older supported versions. Small/medium Home Screen and supported Lock Screen/Watch accessory families. System controls updates and placement; native system clock is unchanged.

Mobile 0.17 foreground Macintosh opens Happy Mac-first, timer secondary with same timer model, and adds one parameterized authenticated local AppShortcut (13 iPhone / 8 Watch module choices). Existing Tools widget medium/large has 6/12 module-specific links. Native shortcut and widget placement is user-controlled; supported screens open without fetching, sending or starting data capture. [Manual Home Screen shortcuts guide](mobile-companion/Home-Icons-Guide.txt).

Workspace Panel 1.0 was also locally built and launched as its own nonactivating floating process; the verified neutral release contains no owner-specific launcher map, actual target paths or screenshots. The public build uses the entire 58-glyph original set, a fictitious manifest example, and exact target validation. Actual desktop placement itself was not independently visually verified. No system Dock replacement or automatic app discovery.

Mobile 0.18 adds app-local searchable settings (10-field strict preference transfer and reset retaining unrelated data) and local multi-note book with pin/tags/search/archive/restore, non-destructive legacy scratchpad migration and explicit file import/export on iPhone. Watch Notes view compiled but not installed at this version. No automatic synchronization; existing Mac Toolbox 1.1 remains a single-note schema v1 tool (plain text/legacy interchange), multi-note Mac candidate not installed or included in this release. Mac Settings 1.1 has six searchable own-preference sections and explicit exact local/public app routes, no system preference write or cross-app data access.

Mobile 0.19 adds eight virtual pet care actions, seven presets and up to 20 custom local scenarios with 1-6 explicitly executed bounded steps. Built-in Work is only a generic pet mode; no actual work/health/sensitive action. Optional timer selection or safe own-module navigation only as final step; active and paused timers are preserved, timer start remains separate. No automation, external commands, background activity, synchronization or real user scenario data in source.

Happy Mac Companion 1.6 adds seven virtual routines, manual local custom scenario editor and pair game; no actual work or health inference, private art or user scenarios included. Separately, Device Workbench 1.0 is a native user-level GUI for own registered Xcode development devices, manual readiness/version checks and explicit user-confirmed fixed app launch only. No system control, remote desktop, device change, install, pairing or security bypass. The public Workbench variant has exact public-project bundle identifiers and generic mock fixtures. Separate local installed app GUI was verified; no actual physical device launch tested by the build.

Mobile 0.20 makes the assistant optional and generic, hidden on untouched installs, with editable local name and explicit approved HTTPS entry points. Legacy valid route/draft preserved; no backend, login, auto-open or automatic sending. Mac Assistant1.1 supports optional local name/visibility and strict ChatGPT /dots links (not the additional mobile service roots). Simpler Home prioritizes Pet/Games, labelled Clock and Timer, Settings immediately discoverable, collapsed optional module list/shortcut guide, minimum 44pt primary targets and accessibility single-column layout. Optional inline Try/Skip persists dismissal. Source/build verification only, not a human usability study or physical UI placement proof.

Mobile 0.21 expands local pet care (10 actions), 16-direction gaze, touch/hold/drag where supported, one-shot observed charge/timer completion, cancellation/priority/cooldown and default-off optional haptics. Existing authored local atlas is used only when validated; neutral fallback remains. Notes protects a private local dirty draft across reopen/crash, explicitly Save/Discard, stale-writer/identity conflict and bounds; draft excluded from book/settings exports. Mac Settings and Assistant1.2 add RU/EN and system language fallback. Native compile/synthetic checks only; physical gestures, human UX or real data not tested.

## Previous mobile update — 0.22 (build 19)

[Mobile Companion 0.22](mobile-companion/README.md) combines the existing local Health journal and System Care device-status screen into the companion app without registering a new app ID. The original standalone apps and their isolated storage are retained: user-selected JSON export/import is explicit, bounded and additive, with conflicting records left unchanged. Watch has an independent local journal, not automatic cross-device transfer. Imported mood records cannot be re-exported to Apple Health. The default hub configuration has **HealthKit disabled**, no new entitlement or permission, and no background health reads. Inactive/background Health content is covered by an opaque privacy screen; history stays hidden on resume. System Care displays public, foreground-only supported device metrics, not general iOS/watchOS cleaning or total CPU monitoring.

Verification of this update: neutral full unsigned Release iOS Simulator/watchOS Simulator SDK builds and synthetic Hub/privacy, notes/draft, pet, settings and timer/route tests passed. Separately, developer-signed 0.22 build 19 installation was independently verified on physical iPhone and Apple Watch under the existing identities/entitlements. Actual UI launch, HealthKit access, personal-data migration, app-switcher timing, widget/Live Activity/complication placement and production App Store distribution were not verified. The public repository remains source only; no personal data, private mascot art, signing profile or compiled app is included. See [Mobile hub QA and migration](mobile-companion/HUB-QA.md).

## Previous mobile update - 0.23 (build 20)

[Mobile Companion 0.23](mobile-companion/README.md) adds calendar-based seasonal pet costumes and local one-shot reactions, static Home/StandBy pet widget families, universal Home route grouping, and optional HealthKit authorization in the two existing Phone/Watch host targets only. Widgets and keyboard have no HealthKit entitlement. The existing Health/Care data model and import/export safety remain unchanged; read authorization and each selected new mood write require separate explicit actions, no background delivery or bulk migration. The separate developer-signed local build 20 installation was independently verified on iPhone and Apple Watch. Neutral unsigned SDK builds passed; physical app launch, permissions, migration, HealthKit data access and widget/StandBy/complication placement were not verified. Neutral source includes no private art, signing profiles, device IDs or user data.

Mac Work actions in Island, Widgets and Companion now open a checked generic Workspace Panel or an explicitly user-selected project folder rather than a preconfigured external service. Additional Island clocks default off on clean profiles, with explicit saved choices preserved. Companion adds optional seasonal presentation and separately opted-in manual weather lookup; no default location, private mascot art, network test or live deployment claimed for these staged neutral Mac changes.

## Latest mobile update - 0.24 (build 21)

[Mobile Companion 0.24](mobile-companion/README.md): independent signed local build 21 installation verified on iPhone and Apple Watch; neutral full unsigned generic iOS/watchOS SDK builds and synthetic tests passed. Own foreground charging clock uses real local date/time and observed power status, with optional off-by-default active idle-home presentation and a pocket of own timer/pet/local calendar events; no system StandBy/Nightstand replacement, system notification access, background behavior, new permission or HealthKit changes. Physical charging transition, lock, runtime permissions and widget placement not verified.

## Additional Mac tools and standalone QA sources

- [Companion 1.8](companion/README.md): optional foreground charging clock and original seasonal visual state. Open-Meteo provider off on clean profiles, manual explicit consent, personal/noncommercial free endpoint; commercial use requires appropriate licensing. Separate local installation and real charging-clock view verified; no private location, artwork or local settings in source.
- [Workspace Panel 1.2](workspace-panel/README.md): optional own Graphite Dock, off by default, up to 8 app-only favorites, generic Work, no system Dock modification. Local installation and persisted enable verified, actual native overlay visibility not independently confirmed.
- [Black Hole 0.1.1](black-hole/README.md): isolated App Sandbox-only simulation and narrow manual reopen workflow with verified code identity and explicit action; no automatic app termination, no document recovery. Separate local install confirmed; no actual target reopen tested.
- [Focus 0.1 QA](focus/README.md) and [Capture 0.1 QA](capture/README.md): independent neutral source projects, distinct QA bundle identities, no ready-to-run binaries or private data. Separate Mac Focus and Capture installed; local iPhone Focus installed, Watch Focus not installed. No real capture, privacy permission or physical mobile UI runtime verified. These are not App Store distribution builds.
