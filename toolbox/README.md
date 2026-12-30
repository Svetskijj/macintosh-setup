# Macintosh Toolbox 1.0

Original compact graphite tools for Mac and a common SwiftUI source supporting iPhone and Watch.
- Decimal calculator: inputs validated, basic arithmetic, zero division rejected; no expression evaluator.
- Stopwatch and countdown (1–60min), pause/resume/reset, monotonic uptime, current app session only. No background alarm or notifications. Completion read when view returns.
- Unit converter for distance, mass, temperature and length.
- Local scratchpad (20,000 characters, app preferences on the same device, not encrypted separately; no reading or syncing Apple Notes).
- Date/calendar without access to events; Watch offers date, calculator, stopwatch/timer.
No network, permissions, autostart, personal data import, or system app replacements.
Mac: ./build.sh tests the shared core and signs the app ad hoc. The executable supports --preview-test (hidden actual default SwiftUI screen). Mobile source can compile against simulator SDKs but is not a full signed or installed device application. No live simulator interaction is claimed.

## 1.1 — перенос блокнота

Экспорт собственной заметки через системный диалог сохранения, JSON UTF-8: {"schemaVersion":1,"text":"..."}.
Импорт JSON v1 либо UTF-8 TXT, максимум 20 000 символов Swift и 128 КиБ файла. Только выбранный файл; предпросмотр не изменяет заметку. Добавить (с разделителем перевода строки), заменить либо отменить. Превышение лимита при добавлении запрещено без усечения. Пользователь сам выбирает папку/устройство/хранилище; нет автоматической синхронизации, доступа к Apple Notes, сетевых запросов или облачных записей по умолчанию. На Watch сохраняется компактный набор инструментов; импорт/экспорт заметок не предусмотрен.

Local Mac-only verified note interchange: explicit import/export standard Files dialog, UTF-8 schemaVersion 1 and text maximum 20,000 characters, bounded input 128 KiB. Preview and deliberate append/replace, no automatic sync or Apple Notes access. Mobile Companion 0.8 has a separate local scratchpad without interchange; standalone Toolbox mobile source compilation is not a deployed app.
