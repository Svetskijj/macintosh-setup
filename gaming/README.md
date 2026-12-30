# Gaming on Apple Silicon Mac

A practical compatibility and performance guide, plus case notes from earlier experiments. This is **not** a game distribution or a ready-to-install native reimplementation. The original source workspace of the experiments is not included; configuration notes below summarize observed results, and the companion scripts here are newly reconstructed, generic tools. They do not install or patch games.

## Before you start

- Obtain the game and any launcher through an authorized store (e.g. Steam) and use your own license. Keep its official authentication/ownership checks intact.
- Check compatibility for the actual Mac model, memory, OS, game version, and compatibility-tool release. Confirm license requirements and upstream project terms before installing any community port or mod.
- Keep a backup of saves and specific settings files. Do not publish saves, executable files, proprietary textures/audio, patched executable images, commercial translation models, or account-bound configuration.
- No cheats, anti-cheat bypass, DRM bypass, modifications of entitlement/license checks, or sidestepping mandatory login are included.
- Use only official tool release pages; a community port is not a publisher-supported macOS build.

## 1. Compatibility routes

| Route | Typical use | Caveat |
|---|---|---|
| Native Apple Silicon build | Developer or community build designed for Metal | Prefer official game builds; community projects may require separately obtained game files |
| CrossOver | Windows game running in an isolated compatibility bottle | Paid product, supported APIs/compatibility vary |
| Wine + WineMetalGL | OpenGL games under Wine translated into Metal | Experimental; release, CPU architecture and Wine versions must match |
| Sikarugir-style wrapper | A wrapper to organize Wine dependencies | Still a compatibility layer, not a native port |
| Virtual machine / Windows gaming PC | When compatibility layer or online anti-cheat cannot work | Confirm architecture, publisher and server support; no compatibility guarantees |

Read the official [CrossOver guide](https://support.codeweavers.com/en_US/crossover-mac-user-guide), [advanced graphics settings](https://support.codeweavers.com/en_US/miscellanous/advanced-settings-in-crossover-mac-26), [WineMetalGL project](https://github.com/metalsharp/WineMetalGL), [Sikarugir](https://github.com/Sikarugir-App/Sikarugir). Tool APIs and versions change; recheck current upstream docs.

## 2. Repeatable testing process

1. Create a separate bottle for one legitimately purchased game in CrossOver. Use CrossOver's supported Steam installation if applicable; install the game through the library and launch normally.
2. Make a separate baseline with default renderer and sync options. Record game version, renderer, resolution, quality, temperature/power conditions and window mode.
3. Make one change at a time: resolution/render scale, anti-aliasing, shadows, reflections, texture pool, VSync or limiter. Test through several representative scenes; return to prior settings on a reproducible crash.
4. Start with a realistic frame-rate target (60 FPS corresponds to a 16.67 ms frame). Use the game's own benchmark/overlay or permitted measurement tool. Mean FPS alone misses stutters; examine p95/p99 frame times and slow frames. Do not run uncontrolled macros, inject code or alter online integrity mechanisms.
5. Save a clean settings profile and documented rollback. Only distribute settings you own or wrote yourself. Measure the final scene again; a screenshot or menu FPS alone isn't a gameplay benchmark.

Use the included script with an **exported, authorized** CSV of positive per-frame interval values in milliseconds. It doesn't connect to a game:

```bash
python3 scripts/frame_stats.py examples/synthetic_frames.csv
python3 -m unittest discover -s scripts -p 'test_*.py'
```

To back up one configuration file using the explicit source and destination you choose:

```bash
python3 scripts/backup_config.py '/path/to/your/config.cfg' '/private/folder/config-before.cfg'
```

Do not put the private backup in Git.

## 3. Historical experiments (anonymous, non-guaranteed)

These figures refer to individual previous tests, not a new verification or promised performance on every Mac. They are grouped by game and omit private paths, screenshots, login status and account-specific files.

### Atomic Heart (CrossOver)

- Output 1920×1200, fixed render scale 80% (1536×960 internal), ultra anti-aliasing, shadow resolution 1024, view distance 100%, vegetation density 75%.
- DXMT/MSync kept during the experiment. This is a trial profile, not a claim that one renderer is best for every release.
- The title launched; GPU load approached 99–100%, but no reliable game FPS capture was available. Don't claim a validated 60 FPS.
- Start with a baseline, test a lighter shadow/effect setting if GPU-limited, and record frame-time results. Keep licensed game and save files local.

### DOOM Eternal

- Earlier CrossOver tuning tried fixed 68–74% scale, VSync, texture filtering, texture-pool changes and selected reductions in reflections/async compute. Combat samples varied (some around 62–66 FPS, occasional lower results); texture flicker and black-screen problems were not entirely eliminated. Avoid claiming issue-free rendering.
- A separate Apple Silicon community Recomp path launched without CrossOver. The historical menu test used 2700×1755 fullscreen, MetalFX Quality, high/ultra lighting and details, anisotropic filter 16×, blur/grain off, 60 FPS cap and measured 58.6–60 FPS in the menu. Combat stability and artifact elimination were not established by that menu test.
- For legitimate ownership and installation requirements use the upstream [DOOM Eternal Recomp project](https://github.com/NightSightProductions/DOOM-Eternal-Recomp). This guide does not distribute the port, game-derived files or offline-authentication changes. Verify upstream requirements and current compatibility.

- A separate ginger-cat cosmetic experiment replaced the first-person appearance and presented a modified character in the in-game menu. It was not fully combat-tested; no model, textures, game-derived files or unavailable original mod code are included.

### Half-Life: Alyx · NoVR

- Earlier experiment with the community NoVR mod launched in a legal installation. First-scene Steam counter: 94–115 FPS at 1920×1200, high detail and reduced MSAA; heavier scenes were not measured.
- A keyboard profile focused on WASD, Shift/Ctrl movement, interaction on F or E as configured, R reload, F5/F9 save/load, and explicit pause/menu. The exact remapping helper source is not recovered here. Use the supported controls/UI in your own release, not arbitrary event-injection.
- See [NoVR official project](https://github.com/HLANoVR/HLA-NoVR) and [launcher](https://github.com/HLANoVR/HLA-NoVR-Launcher) for compatibility and supported store/license requirements. No mod/game files or achievements tooling are bundled here.

### Wolfenstein: The New Order and The Old Blood

- New Order was tested with an OpenGL compatibility path, a separate cache, first at 1280×800, then high settings. A cockpit test showed 59.94 FPS *before* high settings were finalized; combat was not proven stable on that profile.
- Old Blood's later standalone compatibility path used WineMetalGL, graphics/detail tuning, filtering 16× and a texture cache. A 14-second fight averaged 59.97 FPS, and a repeat was near 60 FPS, with occasional stutters. Earlier tuning runs were substantially slower; the result is not representative of all hardware/levels.
- An optional translation overlay concept used locally recognized text over the game window. That experiment's full source and private translation models are not recovered here. No proprietary in-game text corpus or screenshots are distributed.
- Start with upstream [WineMetalGL instructions](https://github.com/metalsharp/WineMetalGL), check compatible Wine architecture/version, use a dedicated prefix/bottle, then tune the actual game with its controls. Never overwrite another installation without backup.

### Other proposed routes

GTA V RP / Majestic was discussed as a possible wrapper/VM path; no successful port was established. Server rules, launcher requirements and anti-cheat compatibility decide whether any such route is supported. Use only the launcher and officially permitted environment; if unsupported, run on a compatible Windows system. No code or patches for multiplayer checks are included.

## 4. Rollback and upstream limits

If a game fails to open, restore the previous supported profile and restart normally. A renderer may show a good menu but fail in fullscreen or stressful gameplay; check changes in a controlled way. Avoid weakening macOS security or bypassing a game's own authentication.

This documentation was reconstructed from earlier conversation notes because the original working source directory was no longer present. It does not imply authorship of the upstream compatibility projects or their assets. For source licenses, game ownership and redistribution conditions, consult the official upstream projects and publishers.
