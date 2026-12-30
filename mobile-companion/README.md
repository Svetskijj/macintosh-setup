# Macintosh Mobile Companion 0.22 · iPhone / Apple Watch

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

### Notes candidate
The Toolbox Notes tab now shares the same local multi-note core as Mac Toolbox.
On Watch the Notes tab supports standard watch text entry, search, pin, tags,
archive and restore. Mac/iPhone support explicit file selection for JSON v2
export/import, legacy v1 and UTF-8 TXT import and body-only TXT export.
The first Notes opening copies the previous scratchpad without clearing it.
No automatic sync, cloud entitlement, Apple Notes API, background read, or
silent replacement. Import retains both conflicting revisions and ignores
repeated unchanged imports; malformed or oversized data remains unchanged.

### 0.19 PetCare

Eight local care actions, original approved local animation adaptations and replay, seven bounded presets including work, twenty local custom scenarios with one to six explicitly selected steps. Each run is explicit foreground user control, no background, network, automatic system actions or private data. Terminal own timer action respects active/paused state. Keep Notes and existing Settings.

### Optional assistant
The optional local assistant module defaults to hidden on clean installations. It has no default account, URL or personal name. Existing valid legacy chat links and drafts are preserved. Enable or hide it in Settings → Modules, and explicitly configure the local display name and one of the allowlisted HTTPS public service entry points or a strict legacy ChatGPT /dots URL. No service is contacted on setup; opening is an explicit action, copying uses device-local clipboard on iPhone, and sending is always manual. The legacy `bro` deep link remains stable; if hidden it opens Settings. Static widget and Shortcuts labels stay generic because extensions cannot access app-private preferences; these never expose a configured name, link or draft. Appearance export/reset does not contain these choices or data.

### 0.20 Optional Assistant and simpler Home

Optional generic Assistant, blank on new install, local editable name and approved official HTTPS service entry points; legacy strict ChatGPT link and draft retained. Explicit copy/open only, user sends themselves. Simplified primary Pet/Games, labelled Clock and Timer, secondary collapsed modules; optional inline onboarding with explicit Try/Skip. No new permissions or user data changes.

### Notes draft protection candidate
An editor records a single bounded local recovery draft under the app-owned
book key plus .draft.v1 as input changes; the saved book is unchanged until
Save. Returning to the Notes tab after interruption offers resume or explicit
discard; no automatic replacement of corrupt recovery contents. Dirty Close
asks Save/Discard/Continue, interactive dismiss is disabled while dirty.
Pending draft blocks a second editor/import, stale recovery or saved book is
rejected. Limit 1 MiB per recovery; oversized mutation rejected without
truncating the previous draft. Archive changes apply only on Save, no permanent
deletion. Draft is excluded from saved-book export and ordinary settings export;
not an independent encrypted store and system backup/force-crash durability has
not been validated on physical hardware. No claim of human usability metrics.

### 0.21 Pet interactions and draft protection

Local pet gaze and gestures on supported surfaces, authored atlas only when verified, priority/cooldown and reduce motion, real observed charge/timer completion, optional default-off haptics, and private local Notes draft recovery with explicit save/discard. No background, automatic system actions, data or new permissions.

## 0.22 — Health и System Care внутри одного приложения

- В главном приложении на iPhone и Watch собственные модули «Здоровье» (локальные отметки/история) и «Система» (доступные показатели устройства). Ни одного нового приложения/ID или автоматического доступа к старому контейнеру. Health и Care открываются только явным нажатием. Watch также получил прямой вход в собственные заметки. Предыдущие настройки, питомец, таймер, заметки и их черновики сохранены.
- HealthKit в этой обычной сборке **выключен**. Прежние разрешения standalone Health не передаются. Код 15 поддерживаемых read-only метрик и единичной явно выбранной записи настроения подготовлен, но без новой конфигурации целевых приложений, provisioning и отдельного разрешения пользователя не запускается. Не включайте capability вслепую. Личный журнал открывается только по нажатию. При inactive/background экран накрывается непрозрачной нейтральной заставкой, показания очищаются, история скрыта до следующего ручного открытия; незаписанный check-in не удаляется. После подтверждённого успешного удаления всего журнала сбрасываются также значения дополнительных шкал.
- Перенос старого Health: в ранее установленном Health экспортируйте собственный JSON через историю в личную локальную папку; в новом Health нажмите «Перенести журнал из файла…», выберите именно этот файл и подтверждайте только добавление. JSON не зашифрован. Старый источник/файл не удаляется, совпавшие UUID/поля не дублируются, конфликтующие записи не заменяются. Разрешены прежний v2 и новый v3, лимит 4 МиБ/10 000 отметок. Перенесённые отметки нельзя повторно отправить в Apple Health, чтобы избежать дублей разных источников. Watch не переносит файлы и хранит свой независимый журнал; старые приложения Health/Care сохранены. Нет общей синхронизации, доступа к Apple Notes, автоматических действий с личными данными.
- Care: доступное дисковое место и физическая RAM, батарея/зарядка, тип локального сетевого пути, нагрев, энергосбережение и до 12 измерений только в текущем видимом сеансе. Таймер показывает длительность просмотра, не uptime ОС. Нет системной очистки, общесистемного CPU, чтения чужого кеша/SSID/IP или удаления приложений.
- Проверки: полные unsigned Release сборки под generic iOS Simulator / watchOS Simulator, синтетические сценарии переноса/дедупликации/конфликта, ограничений/ссылок/файловой защиты, маршрутов, Care lease, заметок, настроек и питомца. Нативный UI privacy cover проверен в изолированном Mac-host preview синтетических данных. Установленные версии 0.22 (build 19) на физическом iPhone и Apple Watch проверены отдельно; это не подтверждает фактический запуск интерфейса, работу HealthKit, миграцию личных данных, VoiceOver, app-switcher timing или размещение виджетов. Старые приложения не удалялись.
- Подробности и команда тестов: [HUB-QA.md](HUB-QA.md).

## 0.23 (build 20) seasonal appearance
Original peripheral pixel accessories (season determined by local Gregorian calendar and explicit hemisphere), decorative calendar snow/sun or user-selected snow/rain/sun/none. This is a themed costume, not actual measured weather or a forecast. Optional slow snow runs only while the pet is visible, moving, not in Reduce Motion, no critical focus/battery/sleep state, and the user allows motion. Optional New Year greeting is an observed local foreground one-shot for Dec 31 / Jan 1 of the same annual event, with explicit visible accessible greeting text and mark only on appearance, using the existing finite priority machine; low battery, running focus, explicit sleep and higher-priority touch/timer/charge reactions win. No new notification, location, permission, remote feed, music capture or external network. On iPhone optional OFF-by-default local active-scene brightness observation reacts only to a significant change with cooldown; never sets brightness. First valid observation establishes baseline; Watch has no equivalent, explicitly labelled. Seasonal settings are separate local-only preferences, not added to legacy schema-1 import/export or its visual reset. No actual user settings, health, media or private mascot assets in this candidate. No real live interaction or weather access verified. Separately, developer-signed local 0.23 build 20 installation was independently verified on physical iPhone and Apple Watch; neutral source-only build does not include that local artwork or signing material.

## 0.23 HealthKit capability (host-only)

The two existing Phone/Watch host targets now have the optional, separately
approved HealthKit capability, single entitlement, and precise purpose strings.
No new app ID, no HealthKit in keyboard/widgets, clinical data, background
delivery, App Groups, CloudKit or sensor-record copying. Existing Health app
permissions and data do not transfer. The installed base 0.22 was capability-off;
this source patch by itself does not install or activate anything.

Open Health from the main app by explicit tap, show the hidden section, then
choose "Подключить показатели" for a single consolidated **read-only** scope:
steps, walking/running distance, active energy, exercise, workouts, sleep, heart
rate, resting heart rate, HRV, respiratory rate, oxygen saturation, VO₂ max,
walking speed, body mass, body temperature (only types supported by that device).
Apple's permission sheet is the user's choice. After returning, show the section
again and choose Refresh; no metrics are queried on application launch or merely
opening the screen. Per-metric read buttons and seven-day graphs remain explicit.
Sensor values are in memory only, cleared when hidden/inactive, with no background
delivery. Empty results do not prove permission was denied or that a value is normal.

Writing remains separate: on iOS 18/watchOS 11+, select a new saved mood check-in
made in this hub and individually confirm its export. Only its time and valence
are written via HKStateOfMind, no notes, other scales or existing sensor copies;
the system must grant that one write type. Imported old records remain excluded
from repeat export. No automatic migration or bulk export. The ordinary local
journal, old standalone Health/Care and private recovery states remain unchanged.

Build checks: generic unsigned iPhone and Watch SDKs with enabled flag; pure
synthetic exact 15-type planner, mood mapping, transfer and configuration checks.
Native permission/runtime data access, physical launch and migration
are not tested by this patch. Installation alone was separately verified for the signed local 0.23 build 20 on iPhone and Apple Watch. Config scope test:
python3 Tests/HubHealthKitConfig/verify.py. See Apple [Configuring HealthKit access](https://developer.apple.com/documentation/xcode/configuring-healthkit-access)
and [Authorizing access](https://developer.apple.com/documentation/healthkit/authorizing-access-to-health-data).

### Happy Mac Home / StandBy widget expansion
The existing `MacintoshPetLauncher` kind now also supplies systemSmall and systemMedium on iPhone. The two faces show the same static optional local pose/neutral fallback and real system-backed clock/date via `.currentDate` on iOS 18+; prior releases use labelled WidgetKit-controlled snapshots, not a continuously refreshed fake clock. Small is suitable for Apple's supported widget-family presentation in StandBy, medium for Home. Existing Lock Screen accessory families and Watch `MacintoshWatchPetLauncher` circular/rectangular/inline remain unchanged (Apple decides available surfaces and Smart Stack selection); no new Watch extension or changed IDs. Tap opens own pet and games. No App Groups, private state, animation, account, permission, health data or network. Add by native widget picker: Home long-press → Edit/Add Widget → Macintosh → Happy Mac; StandBy while charging in landscape on supported iPhone, touch and hold widget stack, add Happy Mac where offered; Watch Smart Stack/complication picker separately. Placement is an explicit user/System UI action; neither generic SDK build nor this code sets the actual Home/StandBy/Watch face. Separate 0.23 installation verified on both platforms; no actual widget placement, StandBy, Smart Stack or complication runtime verified.

Synthetic date plan regression: `swiftc -parse-as-library Shared/WidgetPet.swift Tests/PetWidget/main.swift -o /tmp/pet-widget-test && /tmp/pet-widget-test` on macOS with current SDK.

### Main screen groups
The Health button remains its own direct destination. Device status and Settings
are visually grouped under "Устройство" on iPhone and Watch, not inside Health.
The two routes remain distinct, with 44-point action labels and no new permission.

The universal Tools widget palette keeps 12 unique routes. The sixth medium tile
is now Timer (original geometric hourglass), not the optional hidden Assistant.
No sensitive Health/Care tiles, permissions or app groups were added.

### 0.23 neutral verification
Reconstructed public source from the exact published 0.22 manifest and overlaid the final 0.23 source changes; regenerated the Xcode project without local mascot assets. All five target versions are 0.23 build 20. Generic unsigned Release iOS Simulator and watchOS Simulator SDK builds and host-only configuration test passed independently, as did synthetic seasonal, pet interaction, widget date-plan, Health Hub and privacy tests. The Health runtime and transfer / Care code are byte-identical to 0.22; activation remains explicit and permission-governed, with no background access or expanded data handling. No private artwork, records, signing profiles or physical device IDs are included. No actual launch, permission, migration, widget placement, or real data access verified.

## 0.24 (build 21) charging clock — own foreground, not system StandBy/Nightstand

Device → Charging clock opens a high-contrast live local clock, date, and
battery level/status. Calm appearance only changes this view's colors, never
system brightness. Large text adapts to Dynamic Type; the system controls
screen idle/lock/Always-On. On iPhone the existing 0.23 Happy Mac Home/StandBy
widget remains separate and unchanged. Apple controls StandBy/Watch Nightstand,
widget placement and display sleep; no claim to replace them.

Optional "Авто при зарядке" is OFF by default and local to each device. It opens
once per actually observed charging/full connection only while this app's active
home is visible and the timer is ready. It never replaces an active module,
camera, health draft/permission, running/paused/finished timer or another task.
Manual opening is disabled while a timer is running or paused. Unknown charge
does not count as charging, does not rearm the mode, and is shown as unknown.
A manually opened clock remains until the user closes it; an automatic clock
closes on a real unplugged status. It will not immediately reopen after manual
close while power remains connected. Watch observes supported battery state only,
not a fabricated USB/wireless distinction. Foreground-only polling and iPhone
battery-state notification, no location/network/background delivery, screen idle
override or new permission. Existing local clock format is reused; automatic
preference is separate and not copied between devices or included in legacy
Settings export/reset. Existing HealthKit host configuration unchanged.

Synthetic charging gate and minute-boundary/midnight clock tests, route-only
fixture and generic unsigned SDK compilation; no actual charging transition,
Nightstand/StandBy placement, lock, sensor or permission behavior verified on
physical devices for 0.24. Separately, developer-signed local 0.24 build 21 installation was independently verified on iPhone and Apple Watch; neutral source excludes private artwork and signing material. Installation does not prove launch or runtime charging, lock, permission or widget behavior.

### Own pet events pocket
An explicit bell button beside the mascot reveals only the application's current
timer, observed local charging/low battery, local-calendar holiday and pet pose
or accepted reaction. Unknown charge or inactive screen never fabricates an
event. No notification center/chat access, background process, event history,
unread count or new permission. Existing single/double/long/drag mascot
gestures remain unchanged. The open event pocket or pet mode picker prevents
automatic charging-clock presentation until the home becomes idle.
