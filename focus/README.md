# Macintosh Focus — standalone QA candidate 0.1

Independent product candidate for iPhone/iPad, Apple Watch and Mac, not an installed
or signed production app. It is not a timer-only skin or a duplicate of the Hub:
the three primary home actions are **Next step / Focus session / Inbox**.
Projects, notes, archive and data transfer are secondary. No person, seller
account, business workflow, assistant, health data or private art is configured.
English and Russian labels follow device language (other languages fall back to
English). Body text uses native sizes; the original Graphite Pixel Display font
is bundled for headings and clock only. The original Focus icon is generated from
a deterministic pixel grid (source included). The supplied illustration uses
synthetic records and is not a physical screenshot or human usability test.

## Actual workflow
- Capture a task quickly into the inbox, optionally assign it to a project, mark
  Ready or make it the explicit next action. No automatic prioritisation.
- Start 25-minute Focus or 5-minute Break, pause, resume, explicitly confirm reset
  when active. The focus session records the selected task at start; later
  changing next step does not modify that session or automatically mark work done.
- The absolute deadline is persisted and reconciled on launch/foreground, including
  other open screens through a cancellable foreground deadline waiter. Manual
  system clock changes can affect a wall-clock deadline; no elapsed-attention
  measurement, no background alert, no system Focus mode, no automatic start.
- Projects/tasks/notes can be authored, edited and reversibly archived. Project
  archiving keeps child records. Completing a task clears it as next, not the timer.
- One active editor draft is atomically saved per input change, independently of
  the committed record; resume after interruption. A dirty failed write is
  visibly warned, Continue Later disabled, and iPhone/Mac interactive dismissal
  guarded; explicit Save/Discard only. OS termination cannot be prevented.
- Local records bounded: 60 projects, 250 tasks, 100 notes, 200 completion events;
  160-character titles, 20,000-character detail/note, 1 MiB book limit. Previous
  valid data is retained on write failure. Corrupt local files are preserved;
  recovery settings remain visible, iPhone/Mac can explicitly export a bounded
  raw recovery copy of the app's own unreadable file without altering it.
  Watch cannot present a file exporter; the unreadable file is retained.
- iPhone/Mac explicit user-selected JSON export/import: Focus v1 projects/tasks/notes,
  and legacy neutral Hub Notes v2 export import adapter (title/text/tags/pinned/archived
  preserved). No direct access to Hub app container or OS Reminders. Exact identical
  records deduplicate; a differing ID conflict rejects the whole import instead of
  overwriting. All cross-record links and bounds validated. Active timer, history,
  draft and settings not exported. Watch data stays independent; no sync or cloud.
- Pure-black appearance preference applies to own screen surfaces only.
- QA URL routes strictly screen-only: macintoshfocusqa://home, inbox, projects, notes,
  archive, settings, focus. Unknown schemes, query, credentials, paths rejected.
  None starts a timer or accesses other apps. Scheme is present only in this candidate
  and has not been installed/registered on physical devices.

## Provenance and security
Independent native Xcode project; timer Session copied exactly from neutral Mobile
0.21 (public commit 1b8b1e8578f7f24d2842976b4406cd7125a9eb8d) before adapting Focus
workflow. Original Notes export format is explicitly supported by the adapter.
Existing 0.21 project, bundle IDs, contents, notes, reminder lists and user
preferences are not modified or read. No HealthKit, camera, media, calendar,
EventKit, contacts, remote APIs, analytics, global permission, background monitor,
credential, private asset or real data. Only candidate own data directory and
explicit file chooser access. The QA Mac namespace is separate from all installed
apps; project has future signing sandbox/user-selected file settings but the QA
build is unsigned, not an effective signed sandbox or App Store approval.
Generic unregistered candidate IDs org.example.macintoshfocus.qa.phone/watch/mac.
Do not install, register, sign, publish, or migrate live data until reviewed and
authorized separately. No production bundle registration, signing or device deployment.

## Build and reproducible test (macOS, Xcode)
Project is checked in, generator and icon tool are standard Python 3 only.
No package dependencies or network. Regenerate if needed:
```sh
python3 Tools-generate-icon.py
python3 generate_project.py
xcodebuild -project "Macintosh Focus QA.xcodeproj" -scheme 'Macintosh Focus Phone' -configuration Debug -destination 'generic/platform=iOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project "Macintosh Focus QA.xcodeproj" -scheme 'Macintosh Focus Watch' -configuration Debug -destination 'generic/platform=watchOS Simulator' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project "Macintosh Focus QA.xcodeproj" -scheme 'Macintosh Focus Mac' -configuration Debug -destination 'generic/platform=macOS' CODE_SIGNING_ALLOWED=NO build
swiftc -parse-as-library Shared/FocusSession.swift Shared/FocusCore.swift Shared/FocusDisk.swift Shared/FocusStore.swift Tests/FocusJourneys.swift -o /tmp/focus-journeys
/tmp/focus-journeys
```
Preview (no actual app data, synthetic isolated temporary store):
```sh
swiftc -parse-as-library Shared/FocusSession.swift Shared/FocusCore.swift Shared/FocusDisk.swift Shared/FocusStore.swift Shared/FocusUI.swift Tests/RenderProof.swift -o /tmp/focus-proof
/tmp/focus-proof "$PWD" /tmp/focus-preview.png
```

Verified final: full iOS simulator unsigned build PASS; full watchOS simulator
unsigned build PASS; full macOS unsigned build PASS. Swift synthetic tests PASS:
capture→next→linked session, active timer type guard, pause/resume, relaunch,
deadline recovery/idempotent completion, stale pause after expiry, explicit reset,
project/task/note archive/restore, edit stable ID, draft recover/save/discard,
bounded Focus v1 + existing Notes v2 transfer/conflict, strict routes, EN/RU,
corrupt file unchanged and explicit bounded recovery copy. No actual device
installation, UI-driven simulator test, physical gesture/accessibility evaluation
or human efficacy claim.

## Research-based design rationale, not app efficacy evidence
- Hick (1952) choice-reaction experiments motivate few prominent choices rather
  than equal-weight grids. Fitts (1954) motor performance experiments motivate
  large predictable touch targets. Neither proves this specific app's usability.
- Risko & Gilbert (2016) cognitive offloading review supports the hypothesis that
  quick external capture and a persistent next step reduce the need to hold an
  intention internally. The study does not demonstrate a clinical benefit here.
- Rubinstein, Meyer & Evans (2001) demonstrated switching-time costs in controlled
  task switching experiments. Here, optional project/notes capture and an
  explicit single next task avoid automatic context switching.
- Mark, Gudith & Klocke (2008) interrupted work study observed speed/stress
  tradeoffs; avoid unsolicited prompts or alerts by default, preserve drafts and
  session continuity instead. Not evidence of personal productivity improvement.
- Apple HIG layout/disclosure/accessibility motivate progressive disclosure,
  familiar controls, native body text, large targets and simple explicit steps.
  Actual VoiceOver, Watch usability and cross-device reliability require later
  task-based testing with users; no unsupported claim of universal satisfaction.

References:
- https://journals.sagepub.com/doi/10.1080/17470215208416600
- https://pubmed.ncbi.nlm.nih.gov/13174710/
- https://pubmed.ncbi.nlm.nih.gov/27542527/
- https://pubmed.ncbi.nlm.nih.gov/11518143/
- https://doi.org/10.1145/1357054.1357072
- https://developer.apple.com/design/human-interface-guidelines/layout
- https://developer.apple.com/design/human-interface-guidelines/disclosure-controls
- https://developer.apple.com/design/human-interface-guidelines/accessibility

Separate local 0.1 variant installation verified on Mac and iPhone; Mac Home was inspected. Watch install blocked by development app limit. Public QA IDs are distinct and public source itself was not installed. No actual user records, mobile UI runtime or App Store distribution verified.
