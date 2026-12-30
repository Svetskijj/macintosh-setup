# Macintosh Reminders 1.0

Original local reminders interface. Run ./Build.sh (macOS 14+ Apple Silicon). Native EventKit full access only after explicit user action. The app displays chosen lists and tasks; creates/renames/completes/reopens only after separate confirmation, no deletion or copied records. Watch exposes reading only; no unsupported write API. Shared-list changes may be visible to others and require explicit confirmation. Synthetic draft and date tests do not initialize EventKit; no actual reminder records or permissions tested.
