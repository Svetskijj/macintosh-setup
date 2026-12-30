# Macintosh Black Hole 0.1 candidate

Graphite pixel Happy Mac desktop window with finite gravity animation: choose icon plan, review, confirm, watch selected mock icons shrink into the black hole, restore individually. Default is SIMULATION, never real application control. Reduce Motion uses immediate status change rather than movement. No screen overlay, persistent service, polling, background activity, screen recording, Accessibility, System Events, network, shell execution, unsaved-document suppression, force-quit or global application enumeration.

Manual session is deliberately limited to exact own Workspace Panel, Toolbox and Settings identifiers and fixed relative bundle URLs. Explicit Check inspects only those three running metadata and signature/identifier/path. Explicit Select records in RAM only; user must close app themselves through its normal menu and handle save prompts. Check again confirms exact app absent before visual disappearance. No quit API at all: we cannot reliably know which third-party/own windows have unsaved data or active operations. Not eligible: system/Finder, ChatGPT/Codex/Terminal, browsers, editors, audio/recording/capture or any other apps. No arbitrary bundle picker. Reopen is an explicit user confirmation, revalidates exact path (no symlink), identifier, strict signature, and absence; uses NSWorkspace.openApplication. Does not restore files, windows or app state. Re-open failure, stale or invalid metadata shown, manual session can be cleared; no bulk actions. Async callbacks invalidated on clear. Runtime real selected apps remain untested; no device installation or actual reopen/close undertaken in candidate evaluation.

Offline ./build.sh creates signed local bundle and runs pure synthetic Session/ManualState tests. --render-demo output.png and --render-demo --manual-preview output.png render synthetic static previews, no real app metadata or launch. Actual UI animation timing, real manual workflow and real launch result need separate user-approved QA. No production readiness/effectiveness claim for external applications.

Design references (official Apple): NSRunningApplication.terminate may return before actual exit; document save/termination flow depends on target app, hence no automatic quit:
https://developer.apple.com/documentation/appkit/nsrunningapplication/terminate()
https://developer.apple.com/documentation/appkit/nsapplication/terminate(_:)
https://developer.apple.com/documentation/appkit/nsworkspace/openapplication(at:configuration:completionhandler:)
https://developer.apple.com/design/human-interface-guidelines/undo-and-redo
https://developer.apple.com/design/human-interface-guidelines/motion
https://developer.apple.com/design/human-interface-guidelines/feedback/
https://developer.apple.com/help/app-store-connect/manage-app-accessibility/reduced-motion-evaluation-criteria
Clear visibility, preview and explicit status/reversal follow HIG feedback and undo. Only simulation has actual reversal of state; reopen is not undo of a process.

## App Sandbox candidate
The effective entitlement is solely com.apple.security.app-sandbox=true. No network, file-access exceptions, app groups, Apple Events, accessibility or other permission entitlements. Default is SIMULATION. Sandbox restrictions may deny even fixed application path verification; if zero packages can be checked, manual mode says unavailable and does not request access. Each reopen remains gated on exact path/signature/identifier/running state and user confirmation. Manual mode is not represented as a proven capability, and no real action was exercised. The icon is a new neutral deterministic pixel illustration (Source/make_icon.py).

## Review candidate
Pinned the reviewed static code CDHash after strict signature validation and checked it again before selection/reopen and on completion. Missing/unavailable or changed code identity fails closed. This reduces same-ID replacement risk, without claiming atomic filesystem launch identity (TOCTOU remains). Clear session and switch to simulation disabled while a reopen request is pending; UI explicitly says an already dispatched launch cannot be cancelled. Static tests verify pending reset rejection. No real app launches or sandbox grants tested.

Public QA variant uses separate bundle ID and only exact fixed generic Documents/Macintosh Setup public-module paths and IDs. Actual local signed sandbox review version 0.1.1 was separately installed; no actual target reopen, automatic quit, or state recovery verified.
