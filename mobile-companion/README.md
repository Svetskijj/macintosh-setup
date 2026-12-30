# Macintosh Mobile Companion 0.21 · iPhone / Apple Watch

Самостоятельный исходный проект в едином графитовом стиле, без сторонних библиотек, закрытых API, сети, аккаунтов или чужих данных.

## Что реализовано

- Питомец Happy Mac внутри собственного приложения iPhone и Watch: небольшая пиктограмма, коснитесь для показа/скрытия прежнего таймера. Виджеты и собственная Live Activity открывают управление напрямую. Состояния: отдых/сон при неактивном приложении, низкий заряд (статично), радость при зарядке/завершении таймера, фокус при реально запущенном режиме, ожидание при известном отсутствии сетевого пути. Неизвестный заряд не превращается в «низкий». Анимация лёгкая, только при активном видимом питомце; при скрытии, открытии управления и Reduce Motion статична. Никаких задач, глобальных вызовов, уведомлений, музыки, фонового захвата, искусственных аудиоволн или изменения системного Dynamic Island. Виджеты/компликация — статичные значки, Live Activity — штатный прогресс собственного таймера.
- Оригинальный монохромный резервный пиксельный персонаж встроен как программная геометрия, не является копией пользовательского рисунка. Опциональный разрешённый локальный атлас можно добавить в папку `PrivateMascotAssets/` с `atlas.png` и `manifest.json` (схема v1, SHA-256, top-left координаты, размеры/кадры и состояния rest/sleep/lowBattery/celebrate/running/waiting/static). Запустите `python3 generate_project.py --local-mascot`, чтобы Xcode включил эту папку в два локальных приложения, но не расширения виджетов. При отсутствии/ошибке атласа используется только оригинальный резервный персонаж. Не включайте личную графику в Git или общие архивы; обычный `python3 generate_project.py` создаёт чистый публичный проект без папки ресурсов. Исходный публичный пакет не содержит атлас, его manifest или персональный рисунок.

- Только в активном окне iPhone/Apple Watch: компактные иконки локального заряда/зарядки и доступности сетевого пути через публичные UIDevice/WKInterfaceDevice и NWPathMonitor. Не проверяет интернет, имя Wi-Fi, IP, чужие активности. При уходе приложения из активного состояния прекращает мониторинг и освобождает ресурсы, исходное состояние мониторинга батареи восстанавливается. Без фонового наблюдения, сетевых запросов, логов или Live Activity системных событий. Точный результат зависит от устройства и ОС: сборки под симуляторы проверены, реальные устройства и показ индикаторов ещё нет.

- iPhone: крупный монохромный таймер, две пиктограммы пресетов (25 мин фокус и 5 мин отдых), пауза/продолжение, сброс, плавное изменение цифр и кольца, монохромная шкала из 12 вертикальных сегментов реального оставшегося времени (заполняются по доле длительности), VoiceOver и Reduce Motion.
- ActivityKit: при запуске собственного таймера создаётся Live Activity без сервера или push token. В поддерживаемом iPhone — компактная, минимальная и развёрнутая формы Dynamic Island; также экран блокировки. На развёрнутом Island и экране блокировки — нативный монохромный ProgressView с интервалом таймера и точный штатный отсчёт; в компактных формах сохраняется значок/цифры. Это не музыкальные волны и не сегментированная Live Activity-анимация поверх возможностей ОС. Тап открывает окно управления, где можно нажать паузу/сброс. Истечение таймера отражается как 00:00; при возвращении приложения просроченная сессия сначала завершается локально и не запускает новую Live Activity. система решает продолжительность видимости Live Activity; приложение очищает её при следующем активном входе. Нельзя обещать фоновое мгновенное удаление.
- iPhone WidgetKit: маленький домашний и два Lock Screen виджета являются быстрыми ярлыками таймера, а не дубликатами живого отсчёта.
- Apple Watch: самостоятельный локальный таймер с теми же двумя режимами, графитовым оформлением и вертикальной шкалой реального остатка времени; круглое или прямоугольное осложнение/Smart Stack — ярлык приложения. Данные iPhone и часов **не синхронизируются**. На поддерживаемых связках ОС iPhone Live Activity также может показываться на Watch по решению системы, но это здесь не тестировалось.
- Состояние таймера хранится локально через UserDefaults; старые события, адреса, здоровье, музыка, уведомления и звонки не считываются. Обратный сдвиг часов не увеличивает оставшееся время выше длительности пресета.

Тема не заменяет штатный Dynamic Island, системный циферблат, домашний экран, часы, уведомления или музыку. Внешний вид системных поверхностей, системные анимации, цвет виджетов и размещение решает ОС. Доступность Live Activity зависит от настроек и поддерживаемой модели iPhone.

## Сборка и установка

1. Установи полный Xcode с iOS 17+ и watchOS 10+ SDK; для физической подписи подключи Apple Account и выбери Team в Signing & Capabilities каждой из четырёх целей. Нужен доступ к разблокированным устройствам и, если запросит ОС, Developer Mode. Не отключай системные защитные механизмы.
2. Открой `Macintosh Mobile Companion.xcodeproj`. В нём две независимые схемы: **Macintosh Phone** и **Macintosh Watch**; каждая автоматически включает собственное расширение WidgetKit. Уникальные Bundle ID для своей команды можно изменить, сохранив у расширения префикс ID родительского приложения. Исходные идентификаторы общие, не привязаны к личному аккаунту.
3. Выбери схему Phone, симулятор поддерживаемого iPhone или физический iPhone; Cmd+R. Запусти один режим, сверни приложение, проверь Lock Screen и Island. Пауза/продолжение/сброс из приложения должны обновлять Live Activity. Разрешение Live Activities включается штатно в настройках, если отключено. Не обещается, что Live Activity появится в самом Island без аппаратной поддержки.
4. Выбери схему Watch, подходящий симулятор или подключённые Apple Watch. Запусти, проверь таймер и его локальное восстановление. Циферблат → редактировать осложнение → Macintosh Timer. В Smart Stack добавь модуль через стандартную галерею (на доступных версиях OS). Виджет запускает приложение, не показывает общую таймерную сессию.
5. Если хочешь убрать проект, удали только эти два приложения и их виджеты штатным способом. Для удаления исходников удали только папку проекта. Другие приложения, учётные данные и системные настройки не меняются.

При необходимости проект можно воссоздать локально командой `python3 generate_project.py`. Генератор не скачивает зависимости, не подписывает приложения и не читает пользовательские данные.

## Проверки

- `plutil -lint` для project.pbxproj и четырёх Info.plist.
- `swiftc -frontend -parse` для всех Swift файлов.
- `swiftc Shared/TimerState.swift Shared/PetPose.swift Tests/main.swift -o /tmp/macintosh-timer-test && /tmp/macintosh-timer-test` — тринадцать проверок ядра и семь проверок состояний питомца: только два режима, начальное состояние, пресет, ход таймера, сдвиг времени, пауза, сериализация, продолжение, завершение и сброс/новая сессия.
- Xcode 27.3 (27C47), SDK iOS Simulator 27.3 и watchOS Simulator 27.3: обе схемы собраны с EXIT 0 / BUILD SUCCEEDED, без подписи, физических устройств и запуска симуляторов. Проверены встроенные расширения WidgetKit, идентификаторы/версия продукта, флаги NSSupportsLiveActivities и WKWatchOnly. iPhone и Watch simulator .app и .appex — arm64. Локальная 0.5 собрана с разрешённым атласом; SHA совпал у ресурсов приложения, шесть кадров разных состояний и отсутствие актива в резервном режиме проверены изолированным native Swift тестом без UI. Чистый публичный вариант, заново созданный без локального атласа, также успешно скомпилирован под обе simulator SDK; обе собранные .app не содержат папку PrivateMascotAssets. Единственное замечание Xcode — пропуск AppIntents metadata extraction (проект не использует AppIntents). Реальные Dynamic Island, виджеты, iPhone/Apple Watch и визуальное поведение ещё не проверены, программы не установлены. Это исходники, не подписанные IPA/App Store бинарники.

## Повторить компиляцию без подписи

При уже установленных SDK (для нейтрального публичного проекта сначала `python3 generate_project.py`; для локального разрешённого атласа отдельно используйте флаг `--local-mascot`):

```bash
xcodebuild -project 'Macintosh Mobile Companion.xcodeproj' -scheme 'Macintosh Phone' -configuration Debug -sdk iphonesimulator -destination 'generic/platform=iOS Simulator' -derivedDataPath ./BuildPhone -jobs 2 -disableAutomaticPackageResolution CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY='' build
xcodebuild -project 'Macintosh Mobile Companion.xcodeproj' -scheme 'Macintosh Watch' -configuration Debug -sdk watchsimulator -destination 'generic/platform=watchOS Simulator' -derivedDataPath ./BuildWatch -jobs 2 -disableAutomaticPackageResolution ARCHS=arm64 ONLY_ACTIVE_ARCH=YES CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY='' build
```

Для физического устройства требуется его штатное pairing/trust, Developer Mode (на устройстве владелец подтверждает перезапуск, разблокировку и включение), Xcode Apple Account/Team и подпись приложения/расширений. Не включайте Developer Mode или не перезапускайте устройство без ведома владельца. Симуляторные приложения не предназначены для установки на настоящее устройство.

## Справка Apple

- [ActivityKit: Live Activities](https://developer.apple.com/documentation/activitykit/displaying-live-data-with-live-activities)
- [WidgetKit: DynamicIsland](https://developer.apple.com/documentation/WidgetKit/DynamicIsland)
- [WidgetKit: изменение размера и семейства виджета](https://developer.apple.com/documentation/widgetkit/supporting-additional-widget-sizes)

- [Enabling Developer Mode on a device](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device/)
- [Running your app on simulated or physical devices](https://developer.apple.com/documentation/xcode/running-your-app-on-simulated-or-physical-devices)
- [Managing your simulated and physical devices in Device Hub](https://developer.apple.com/documentation/xcode/managing-your-simulated-and-physical-devices-in-device-hub/)

### 0.6 — локальные действия питомца

- В компактной панели доступны прямой запуск/пауза текущего таймера и меню режимов: автоматически, игровая тренировка (30 секунд), работа, отдых, сон. Это визуальные режимы, а не наблюдение за физической активностью или работой пользователя. Таймер фокуса/перерыва имеет приоритет; низкий заряд и неактивное состояние сохраняют защитный приоритет.
- Анимация работает только в видимом активном приложении, уважает Reduce Motion. Никакого глобального перехвата вызовов, музыки, уведомлений или фонового мониторинга. Режимы не сохраняют историю. Собственная Live Activity и Watch complication по-прежнему открывают управление; системная компоновка остаётся под контролем ОС.

### 0.6.1 — виджет питомца

Домашний виджет Macintosh Timer, компактная область собственной Live Activity и Watch complication показывают статичную пиксельную позу. Локальная сборка может содержать один разрешённый PNG кадр, публичная использует оригинальное нейтральное пиксельное изображение. WidgetKit управляет частотой и отображением; постоянной анимации, глобального питомца поверх других приложений или доступа к журналам нет. Виджет остаётся быстрым входом в таймер.

### 0.7 — набор ретро-виджетов

Macintosh Timer: малый виджет с питомцем, средний — питомец, дата, неделя, снимок системного времени и быстрый вход в таймер. Macintosh Calendar: отдельный нейтральный виджет даты и недельной полосы. На Watch прямоугольный виджет показывает питомца, дату и переход к таймеру; отдельная complication календаря показывает системную дату. Никаких личных событий, календарных разрешений, фальшивых показателей, фоновой анимации. Снимок времени обновляется по возможностям WidgetKit, не гарантируется непрерывный ход часов. Live Activity прежняя — только собственный таймер.

### 0.8 — инструменты внутри существующего приложения

Macintosh Timer включает инструменты без отдельного приложения: iPhone калькулятор, конвертер, локальный блокнот, календарь и секундомер/таймер; Watch компактный калькулятор, время и дата. Локальный блокнот хранится только в настройках приложения, отдельно не шифруется; не записывайте секреты. Закрытие панели сбрасывает её вспомогательный секундомер/таймер, основной фокус-таймер остаётся независимым. Виджет Macintosh Tools на Watch и ссылка в среднем iPhone виджете ведут только в собственный Toolbox. Режимы не синхронизируются; никакой передачи записей или пользовательских данных. Проекты Watch и iPhone пока самостоятельные.

### 0.9 — камера и настройки

На iPhone отдельный модуль камеры: только явное «Включить камеру» может запросить системное разрешение; локальный предпросмотр, снимок по кнопке и native share/save sheet по явному действию. Сеанс останавливается после снимка, закрытия, перехода в фон; снимок только в памяти, не отправляется автоматически. Нет микрофона, видео, фоновой съёмки, доступа к медиатеке, распознавания лиц или загрузки. На Watch отдельного модуля камеры нет: самостоятельное приложение не управляет камерой iPhone. Настройки на обоих устройствах управляют только контрастом, видимостью индикаторов, движением питомца; iPhone может открыть штатные настройки этого приложения кнопкой. Системные параметры и разрешения не меняются программно.

Ручной обмен заметкой между Mac Toolbox 1.1 и iPhone: явный выбор JSON schemaVersion 1 или UTF-8 текста через Files, ограничение 128 КиБ и 20 000 символов, предпросмотр, подтверждённое добавление/замена. Экспорт только через стандартный диалог; нет фоновой или автоматической облачной синхронизации, доступа к Apple Notes. Блокнот остаётся локальным, ключ прежней заметки не меняется.

Питомец: отдельная игровая панель на iPhone и Watch с касанием/свайпами внутри собственной панели, реакцией на ручной ввод, тремя мини-играми (реакция, память, сбор/кормление), доступными подписями и Reduce Motion. Позы из локально разрешённого атласа используются только в видимом интерфейсе; «кормление» — игровая анимация награды. Никакого глобального перехвата ввода, фонового наблюдения, реальных платежей, сетевой игры или медицинских данных. Сохранение лучших результатов отдельно включается пользователем, по умолчанию выключено.

### 0.10 — видео и выбранные фотографии

Видео на iPhone: явная кнопка записи; микрофон отдельно выключен по умолчанию, запрос разрешения только при выборе звука и нажатии Record. После первого системного разрешения запись не начинается автоматически: нажмите Record повторно. Видимый красный индикатор, остановка при фоне/закрытии, локальный временный MOV до 2 мин/100 МБ; пользователь отдельно выбирает native share/save, временная копия удаляется при закрытии. Никакого фонового видео/аудио, автоматического сохранения, геолокации или загрузки. Фото: только до шести явно выбранных изображений через PhotosPicker, уменьшенные копии до 1600 пикселей, просмотр, поворот, избранное в памяти, экспорт копии. Нет полного доступа к медиатеке, поиска лиц или изменения оригиналов. Watch не имеет своей камеры, видео/Фото модуль на Watch отсутствует.

Календарь и Напоминания: собственные панели EventKit. При открытии панель не запрашивает доступ и не читает данные; только явная кнопка и системное разрешение. Apple предоставляет полный доступ по соответствующему API: iPhone календарь читает выбранный месяц и может вызвать штатный редактор нового события только по кнопке; существующие события не изменяются. Напоминания показывают выбранные списки и создают, переименовывают или отмечают задачи только после отдельного подтверждения, без удаления и копирования. На Watch обе панели только чтение выбранных данных. Нет автоматического опроса или фонового сбора.

### 0.11 — Macintosh Keyboard

Native iPhone keyboard extension embedded in the existing app; separate extension ID, no fourth app slot. RU/EN rows including ё, shift/caps, numbers, symbols, space, backspace, return and globe. Only immediate text-input commands; no document context, selection, clipboard, key history, network, analytics or shared storage. RequestsOpenAccess=false. User must enable it in Settings > General > Keyboard > Keyboards > Add New Keyboard > Macintosh Keyboard. Do not enable Full Access. Secure input remains native; some host apps disallow custom keyboards. Host-only preview does not emit text. Watch uses own app-level style, no system keyboard extension.

Original Graphite Pixel Display font is bundled only within the application and keyboard extension, not a system font replacement. Additional Macintosh Tools widget provides explicit links to the existing local toolbox and timer; no personal data or new entitlement. The separate current Macintosh Calendar widget remains.

### 0.12 staged ergonomics and Bro

Explicit RUS/ENG/123/#+= tabs, active shift/caps, proportional keys, a wide space and stock-like compact RU rows with Ё/Ъ on the upper row. Same offline keyboard, no added permission or context access. Bro is a local editable draft/preset view on iPhone and Watch; only user-configured allowlisted official ChatGPT /dots URL, no prefilled personal route. iPhone explicit Copy and Open operations; Watch opens a configured link only if supported, no automatic copying/sending or account login. Drafts remain local.

### 0.13 app icon only

Original public pixel-icon pack happy-mac-companion glyph, 32x32, generated to opaque 1024x1024 sRGB PNG with integer nearest-neighbor scaling and padding. Native AppIcon asset catalogs for iPhone and watchOS app targets; no private art, third-party icon modifications or new capabilities. All functionality and existing IDs unchanged.

### 0.14 Lock Screen accessory widgets

Dedicated neutral pixel Date, Timer, Tools and Happy Mac accessory widgets, including supported Watch families. Date uses calendar-day boundaries; launchers open their own app controls; no fake countdown or battery. The existing actual Timer Live Activity is unchanged. Widget placement is user-controlled and not automatically modified.

### 0.15 Month and opt-in timer alerts

Macintosh Calendar / Month adds medium and large full month grid and original pixel clock snapshot; the current day is highlighted. Lock Screen date accessory remains compact. Own optional Timer Alerts default OFF, native local notification permission requested only on explicit enable; one real started deadline, pause/reset cancels its own request, no other app notifications, push or data. No live alert was triggered during verification.

### 0.16 Macintosh Clock

Foreground native Clock with 12/24/system format, optional seconds, local date, existing stopwatch and timers. Separate Macintosh Clock widget in existing extensions, native system-backed currentDate on iOS 18 / watchOS 11 or later; labelled 15-minute snapshots on older supported OS. System controls scheduling and placement; native clock not replaced.

### 0.17 Happy Mac-first main screen and module shortcuts

Macintosh foreground app opens on the pet hero and secondary timer state, with a separate full timer sheet retaining the same model. Direct local module routes and one authenticated foreground AppShortcut (13 iPhone / 8 Watch module choices); Tools widget medium/large offers 6/12 independent local links. No new IDs, no automatic private data or camera access, no placed Home Screen shortcut assumed. Optional private owner-supplied art stays local; neutral source includes only original fallback.

Verification: exact combined generic iOS/watchOS SDK builds and synthetic route, module metadata, timer/alert, clock and calendar regression tests PASS. Official signed physical iPhone 0.17 installed independently verified. Watch retains last verified 0.11 due disconnected transport. New display name Macintosh; no user Home Screen or shortcut placement modified. See [manual separate-icon guide](Home-Icons-Guide.txt).

### 0.18 Notes and Settings
The Toolbox Notes tab adds a local multi-note core. The separately staged Mac Toolbox 1.2 candidate uses the same format but is not installed or included in this release; existing Mac Toolbox1.1 accepts legacy JSON v1 / plain text, so single-note TXT export is a manual interchange option.
On Watch the Notes tab supports standard watch text entry, search, pin, tags,
archive and restore. Mac/iPhone support explicit file selection for JSON v2
export/import, legacy v1 and UTF-8 TXT import and body-only TXT export.
The first Notes opening copies the previous scratchpad without clearing it.
No automatic sync, cloud entitlement, Apple Notes API, background read, or
silent replacement. Import retains both conflicting revisions and ignores
repeated unchanged imports; malformed or oversized data remains unchanged.

Expanded own Settings: searchable app-only palette/accessibility/pet/clock/navigation options and timer alerts, 10-field strictly validated preferences import/export with preview/apply and reset of only the visual preferences. No real permission changes, account data or cross-app preference writes. Verification: exact neutral SDK builds and synthetic Settings/Notes/route/clock/timer tests passed; actual signed iPhone0.18 independently confirmed installed, Watch last verified0.11. No real notes, preferences, permissions, widget placement or UI runtime tested.

### 0.19 Virtual pet care and scenarios

Eight local care actions, seven presets (Morning, Work, Focus, Break, Sport, Rest, Evening), and up to twenty custom scenarios of one to six explicit steps. The virtual care animations adapt the existing local art or generic fallback, not newly authored approved poses. Running a scenario only selects it; each step requires Execute. Safe own-module navigation or timer preset selection only at final step; active/paused timer never replaced; actual start remains in timer UI. Confirmed one-scenario deletion, no background, arbitrary URL/command, health activity, cross-device sync or automatic system actions. Synthetic tests and exact generic both SDK builds passed; physical iPhone 0.19 independently confirmed installed, Watch 0.11 last verified. No actual user scenario/prefs accessed and no physical UI tested.

### 0.20 Optional Assistant and simplified Home

Optional generic Assistant, hidden on untouched installs, blank local display name/URL/draft. Existing valid strict route and local draft preserved; explicit profile name/visibility and approved official ChatGPT, Gemini or Copilot HTTPS root or strict legacy ChatGPT /dots link. No arbitrary host or URL, automatic opening, login, reading or sending. iPhone explicit local-only copy/user opens service and sends independently. Watch follows OS availability. Hidden module redirects stale shortcuts to Settings; static gallery retains generic non-personal tile. Simpler Home with Pet/Games prominent, labelled Clock/Timer and immediately visible Settings, secondary collapsed modules/shortcuts, optional inline Try/Skip persists dismissal, 44pt primary targets and single-column accessibility layout. Both generic SDKs and regression tests passed; actual signed iPhone0.20 installed independently verified, Watch last verified0.11. No actual user config/link/draft accessed, no runtime/UI placement or human study tested.

### 0.21 Local gestures and safe note draft recovery

Ten pet care actions, 16-direction gaze, iPhone local tap/double/hold/drag and smaller Watch tap/hold, distinct real observed timer-completion/charge edges, priority guards, finite cooldown and stale expiry, Reduce Motion and default-off haptics. Only the exact validated local owner-supplied atlas or generic original fallback; no system input observation, private records, fake health/music activity or background capture. Notes persists a separate bounded dirty local editor draft, restores it without replacing the committed book, exact identity/conflict guards, explicit Save or Discard, handles app reopen/crash-after-save; draft excluded from book export and settings transfer. Synthetic tests and full neutral both SDK builds passed; physical iPhone0.21 independently confirmed installed, Watch last verified0.11, no actual physical gesture, alert, user note, permission or widget UI tested.
