# Happy Mac Companion

A separate small macOS companion panel with original fallback pixel artwork, local clock, a five-minute timer and explicit navigation to other utilities. The animated visual responses are ordinary interface effects, not a reconstruction of another app's pet or music-beat detection.

Build with macOS 13+ and the Command Line Tools: run `./build.sh` (includes a synthetic self-test) and open `Happy Mac Companion.app`. It's locally ad-hoc signed; do not lower system security to install it.

- Studio / Island / Health buttons open the corresponding already-built app only after a click. By default the public build looks for sibling `studio/`, `island/`, `health/` folders when built in this repository; otherwise choose the project root using the folder picker. Missing apps are disabled. The optional Wildberries seller link opens the ordinary public website in your browser only when clicked, not account data.
- Use your own artwork if wanted: place an authorized `Companion.png` in the selected workspace. There is no included personal art, and a generic original pixel sign is displayed if absent. Do not commit personalized images (add them to a private folder or ignore them).
- The timer runs locally in the visible application. Floating window is optional and disabled by default; Hide, Dock, and Command-Q control the window/process.
- Optional Music and sound is off by default. After enabling and granting the normal macOS Automation permission, it reads only the currently playing track/artist/position from Music; prior/play-pause/next commands happen solely after direct buttons. Volume is changed only by explicit Apply and only on a supported output.
- It does not record audio/video, access camera or microphone, read health journals, private notifications, other apps' files, or query network services. The connection/battery indicators use public local system APIs. No autostart, daemon or screen capture permissions.

The self-test uses mock track metadata, a nonexistent app test path, and an isolated preference suite. No live Music reads or volume changes are needed for testing.
