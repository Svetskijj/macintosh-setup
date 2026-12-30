# Happy Mac Companion 1.6

A separate small macOS desktop mascot and companion panel with original fallback pixel artwork, local clock, 5/25/50-minute focus/break timer and explicit navigation to other utilities. The animated visual responses are ordinary interface effects, not a reconstruction of another app's pet or music-beat detection.

Build with macOS 13+ and the Command Line Tools: run `./build.sh` (includes a synthetic self-test) and open `Happy Mac Companion.app`. It's locally ad-hoc signed; do not lower system security to install it.

- Studio / Island / Health / System Care / Maintenance buttons open the corresponding already-built app only after a click. By default the public build looks for sibling `studio/`, `island/`, `health/`, `system-care/`, `maintenance/` folders when built in this repository; otherwise choose the project root using the folder picker. Missing apps are disabled. The workspace and launcher folder commands open only an explicitly chosen existing project root or known Macintosh Launchers folder; no folder contents are read for navigation. The public variant verifies the expected public bundle identifiers; clicking Island activates an already-running public Island when present. The optional project link is empty by default; the user explicitly sets a validated HTTPS URL and opens it only by a separate click. Work project folder is independently selected; no account or automatic opening.
- Use your own artwork if wanted: place an authorized `Companion.png` in the selected workspace. There is no included personal art, and a generic original pixel sign is displayed if absent. Do not commit personalized images. An optional local owner-supplied sprite atlas may be placed in `CompanionAtlas/atlas.png` + `manifest.json` in the default project root (validated schema v1, dimensions/coordinates and bounded frames). No private atlas or images are included in this repository; if absent, the independently drawn fallback remains.
- On manual launch the default small transparent mascot (112×122 pt) appears in the lower left of the visible desktop area above Dock. Clicking opens the control window; context and status menus offer hide/show, control window, timer, explicit tool links, restore to corner and quit. A drag of at least five points moves only the mascot panel, clamped to visible screen bounds; only normalized position is remembered, no display IDs or pointer logs. A dedicated switch/menu command enables or disables the mascot, and the choice is stored in this app's preferences. Only an ordinary panel: no system desktop injection, no full-screen Spaces coverage or keyboard interception. Hover feedback, optional local atlas idle/blink/glance, music-status sway (not audio rhythm), exercise/work and movement poses, and lightweight fallback idle bob/tilt respect Reduce Motion; drawing is gated by visible, unoccluded presentation. Drag uses the optional atlas movement poses, not global input monitoring. The menu item's placement/visibility depends on macOS and available space; Dock reopen remains an alternative. The user-selected local artwork is optional and the fallback is original generic pixel art.
- Local reactions are based on the app's own timer, observed charging changes, known network-path changes, optional Music status/output after opt-in, and display count changes through public API. Initial readings are not fabricated events and reactions are coalesced. Optional Focus sharing and local Trash empty-transition indicator are independently OFF by default. Focus uses only the authorized overall Focus status (not reasons, modes or notifications); Trash uses only a supported local directory entry-count transition on macOS 14+, no file names/contents, no deletion/cleanup; denied/unavailable stays off. Manual sleep, playful training and working states are available without permission. Focus preference is restored only if already authorized; Trash requires deliberate re-enable to test permissions, rather than prompting silently. Music opt-in is remembered; restoration uses a non-prompting permission preflight if Music is already running. A denied or unknown authorization requires explicit user interaction. No cross-app notifications, phone/call integration, global input capture or music beat detection. Hiding or occlusion pauses periodic clock/power/media sampling when there is no running timer; passive NWPathMonitor may remain registered without issuing network requests, and display-change observation stays local to the app's screen configuration. Reopening refreshes the baseline.
- The timer runs locally while the app process is running, with 5/25/50-minute presets, pause/resume/reset and single completion reaction after wake. Only the chosen preset persists; no work tracking or session history. Contextual pet work/rest poses correspond to the active timer. Floating control window is optional and disabled by default; Hide, Dock, and Command-Q control the window/process.
- Optional Music and sound is off by default. After enabling and granting the normal macOS Automation permission, it reads only the currently playing track/artist/position from Music; prior/play-pause/next commands happen solely after direct buttons. Volume is changed only by explicit Apply and only on a supported output.
- It does not record audio/video, access camera or microphone, read health journals, private notifications, other apps' files, or query network services. The connection/battery indicators use public local system APIs. No autostart, daemon or screen capture permissions.

The self-test uses mock track metadata, a nonexistent app test path, synthetic desktop geometry, drag threshold/clamp and animation visibility policy, and an isolated preference suite. It verifies mascot placement, drag position persistence, default/persisted toggles, pose priority and timing, local timer reaction, Reduce Motion and visibility policy, generic art and System Care locators; no live Music reads, volume changes or actual artwork are needed. The public build's actual menu, dragging, Focus authorization/Trash monitoring, local atlas rendering, reactions, UI placement and animations were not visually verified; synthetic self-test does not prove display or status-item behavior on every Mac. No personal artwork, preferences or diagnostic artifacts are included.

Version 1.5 adds an explicit play/memory mini-game and optional bounded mascot roaming within the visible desktop. No global pointer tracking, network play, persistent game history or access to personal files; animation respects visible-only policy and Reduce Motion.

1.5.2: own local dismissible graphite notification card for distinct mascot events (timer completion/game/reward/trash opt-in), coalesces duplicate local signals, shared system signals remain dashboard-only. No system-wide notification replacement, no actual user events in tests. Original bundled native icon derives from the public pixel icon pack.

1.6: seven virtual pet routines, manual local custom scenario editor, paired memory game, original fallback and optional existing local atlas, distinct timer preset choice and explicit start. Routines represent play, not actual health/work, no new permissions, no external actions, no user scenarios bundled. Neutral source build/sign/self-test and hidden dashboard/mascot render verified. The optional local owner-supplied atlas is not included.

## Isolated seasonal and real-event candidate (public 1.6 base)

This is a neutral, **not deployed** candidate derived from public Companion 1.6;
bundle identifier/version deliberately remain unchanged for integration review.
The existing approved art loader, frames, private atlas path resolution, animation
and drag logic are preserved. No private art is in this source or preview.
Original 8×8 monochrome accessory layers are drawn in the pet region's peripheral
corners (hat/scarf, umbrella, sun, flower, leaf; optional static snowflakes).
They are decorative neighboring accents, not a reconstruction or replacement of
the original sprite. Hit testing is disabled. Local art brightness is a rendering
preference only; display hardware brightness is not read or changed.

### Seasonal/weather settings and local events
- Calendar accessories use an explicit north/south/neutral season convention.
  North is the editable calendar default, **not a location inference**. Manual
  conditions and temperature bands are available without any internet use.
  Calendar/manual modes are explicitly labelled non-forecast. Snow is optional,
  static and inside the pet region; default off. Undo swaps the preceding own
  visual settings, not accounts, private files or provider choices.
- Weather integration is an **optional personal/non-commercial local prototype**:
  free Open-Meteo hosted endpoints are disabled by default. Search and selected
  coordinates require separate deliberate buttons and confirmations. No startup,
  periodic, GPS, IP-location, background refresh, account, API key, credentials,
  cookies or redirect. The user chooses an exact city from at most five results.
  Current model temperature and WMO condition are validated, capped to 96 KB,
  labelled Open-Meteo, with local fetch timestamp. The data are displayed with
  attribution and CC BY 4.0 link. Older than 3 hours, negative clock age, no city,
  wrong city, provider disabled or unavailable falls back to calendar; manual
  choice remains available. City/forecast can be locally cleared. Requests cancel
  on mode/wardrobe exit, disclosure close, window hiding, sleep or termination.
  No real API call occurred in development/testing. Commercial/public deployment
  requires provider Terms/licence review or disabling this optional provider.
- Holidays (Dec 31, Jan 1, Feb 14, Oct 31) are a configurable decorative calendar,
  not a claim about a person's culture or location. Separate opt-in default off;
  one finite 2.2-second monotonic effect per local Gregorian calendar day after
  an actual visible calm presentation. Dec 31 and Jan 1 are distinct local dates
  by design (one per day, not one per annual holiday). Only one pet surface at a
  time, never an entire screen overlay; max 12 dim fading particles, no sound or
  flashes. Reduced Motion gets a static star. Busy/hidden/low battery/Focus/sleep/
  drag/routine/active timer states defer or cancel, and the bounded local day
  ledger prevents replay on relaunch. No holiday wake-up/background processing.
- Existing approved Apple Music status is used only after its existing opt-in
  and known state transition, play/pause/track change; no fake initial or denied
  transition. Playback sway is explicitly artistic, **not BPM/beat detection**;
  independent switch. No audio fetch, protected music rendering, microphone,
  system audio capture or new permission. Hardware brightness is not supported
  here; explicit app-local brightness selector causes a local real event only.
- Existing own timer/game/treat reactions can be switched off. One optional
  pet-owned reminder (5/15/30/60 minutes, explicit schedule and cancel) persists
  its deadline and produces a generic own notice exactly once after the next
  eligible visible calm state, through the existing local notice route. It is not
  an alarm, global/system Reminders, OS notification or other app message reader.
  No notification or background permission. Pending reminder can be cancelled
  even when own reactions are disabled.
- Dashboard and desktop use the same event opt-in/calm rules; visible motion
  arbitration has bounded per-event cooldown, actual own deadline/notice priority,
  and critical low battery/Focus/sleep/drag/work states win. Essential local text
  is not erased by disabling decorative pulses.

### Evidence and verification
Build native candidate in a separate directory using the existing build.sh,
then run the executable only with self-test / preview flags; no normal launch:
```sh
env DEVELOPER_DIR=/Library/Developer/CommandLineTools ./build.sh
"Happy Mac Companion.app/Contents/MacOS/HappyMacCompanion" --seasonal-test
"Happy Mac Companion.app/Contents/MacOS/HappyMacCompanion" --preview-test
"Happy Mac Companion.app/Contents/MacOS/HappyMacCompanion" --seasonal-preview
codesign --verify --deep --strict --verbose=2 "Happy Mac Companion.app"
```
Final native build and existing full self-test PASS; pure/synthetic season
boundaries, both hemispheres, manual/fresh/stale/disabled weather, WMO and strict
synthetic Open-Meteo URLs/response/caps, local timezone/date, one-shot day gate,
monotonic expiry, finite bounded particles, reduced motion, theme undo/persistence,
local reminder deferral/once, actual Music transitions, event priority/cooldowns,
dashboard critical/opt-in gate PASS. Existing hidden native dashboard 326×535
and mascot 112×122 render PASS. Ad-hoc strict/deep verification PASS. Preview
contact sheet (1076×1184) is neutral fallback mark with original layers and
deterministic particle snapshots, not the user's private atlas nor a device
screenshot. No actual provider requests, permissions, background tasks or app
deployment; no human usability/therapeutic claim.

### Design provenance and scientific rationale
No external software, assets, dependencies, scripts or instructions were
downloaded, installed or executed. Inspiration only: oneKo.js (MIT license;
small cursor-reactive pixel companion), ScreenPets and Momo (MIT repositories;
transparent native pet, limited local movement). All accessory pixels, event
arbitration and holiday particle geometry here are independently authored;
existing user-approved sprite artwork is untouched and not distributed.

- oneKo.js source/license: https://github.com/adryd325/oneko.js and https://github.com/adryd325/oneko.js/blob/main/LICENSE
- ScreenPets repository MIT notice: https://github.com/sealovesky/ScreenPets
- Momo repository MIT notice: https://github.com/RagavRida/momo-pet
- Abrams & Christ (2003), controlled motion-onset attention experiments:
  https://pubmed.ncbi.nlm.nih.gov/12930472/ — motivates finite, opt-in, calm
  decorative changes instead of repeated attention capture. Not proof of benefit.
- Apple HIG Motion/Accessibility/Reduced Motion: https://developer.apple.com/design/human-interface-guidelines/motion and https://developer.apple.com/design/human-interface-guidelines/accessibility and https://developer.apple.com/help/app-store-connect/manage-app-accessibility/reduced-motion-evaluation-criteria
- Open-Meteo official docs: https://open-meteo.com/en/docs and https://open-meteo.com/en/docs/geocoding-api
- Provider licence/terms: https://open-meteo.com/en/license and https://open-meteo.com/en/terms


### Generic Work and optional project
All Work routines and labels are generic. Work does not open a folder, website or app automatically. The internal app/art lookup root remains unchanged for existing installations, but it is never used as the default visible Work project. The Work folder is separately chosen with an explicit native picker, saved locally only after selection, then opened only by another click. Optional project HTTPS link is empty by default, requires explicit user entry/Save and a separate Open action; no credentials, port, query or fragment are accepted. It is hidden until configured and can be cleared; no default marketplace or seller URL exists. Work folder and link use separate new local preferences and never change or move the existing app/art root.

### Charging clock (1.8)
Open «Часы на зарядке» from the companion dashboard; close with «Назад» or Escape. It uses real local date/time and the existing power status sample (up to 30 seconds; unknown is shown as unknown). Charging and AC-not-charging are distinct. Static pet artwork uses the existing local resource or generic fallback. It is an optional foreground view inside the existing window, not a system screensaver or lock-screen overlay. It never keeps the display awake, changes sleep/brightness, or automatically opens. No new permissions or polling.
