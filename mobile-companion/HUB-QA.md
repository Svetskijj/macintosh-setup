# Mobile 0.23 (build 20): объединённые модули, безопасность и QA

Версия 0.23 сохраняет существующие bundle IDs и включает только HealthKit capability существующих host Phone/Watch, честные usage strings и compile flag HUB_HEALTHKIT_ENABLED. Активированная возможность требует соответствующего профиля и отдельного персонального системного разрешения после установки; разрешение старого standalone Health не передаётся. Widgets/keyboard не получают HealthKit. Официально: https://developer.apple.com/documentation/xcode/configuring-healthkit-access и https://developer.apple.com/documentation/healthkit/authorizing-access-to-health-data . Никакой реальной HealthKit авторизации/чтения/записи не проверялось.

## Перенос

Два старых самостоятельных приложения остаются нетронутыми. Прежний Health экспортирует JSON v2 с ISO8601 датами. Выберите его непосредственно через Files в новом Health. Прочитанный файл ограничен 4 МиБ и выбран пользователем; обычный файл, без следования ссылкам, проверяется дескриптор и размер. Предпросмотр содержит только количество новых, совпавших и конфликтующих записей. Новые добавляются по подтверждению, старые не заменяются. Локальный v3 хранит уникальные IDs, точные даты и importedIDs; импортированные отметки защищены от повторного экспорта настроения в Apple Health. Неизвестные/повреждённые поля, необоснованные теги и превышение лимита отклоняются. Источник никогда не удаляется. JSON экспорт требует собственного безопасного места хранения: он не является зашифрованным архивом. Папка нового журнала в собственном app container: POSIX 0700, файл 0600, atomic complete file protection в iOS/watchOS и исключение из backup; не облачная синхронизация. Watch не имеет файлового переноса в этом кандидате. Сохраните прежний Watch Health, если там есть записи. Нет автоматического доступа между app containers. Дождитесь личной проверки данных прежде, чем обсуждать удаление старых приложений. Care прежнего мобильного приложения хранит только текущие временные замеры, переноса нет.

## Privacy and device status

Health доступен только явным нажатием, URL/App Intent не могут открыть чувствительный модуль. Неактивное состояние и фон закрывают экран нейтральной непрозрачной заставкой без fade, отключают hit testing/accessibility underneath, очищают физические показатели и оставляют историю скрытой при возвращении. Несохранённое состояние отметки остаётся в памяти; это не обещание восстановления после завершения процесса. При удалении журнала только явное подтверждение и успешное удаление сбрасывают все шкалы. App-switcher/lock timing подлежит проверке на физическом устройстве. Care измеряет только открытый активный экран и прекращает при уходе; показывает elapsed текущего просмотра вместо raw system uptime. Не удаляет ничего, не читает чужие приложения или содержимое файлов. Общий battery-monitoring lease возвращает исходное состояние только при последнем освобождении.

## Воспроизводимые тесты — синтетические данные

В каталоге mobile-companion выполните (macOS 14+ и Xcode):

    xcrun swiftc -target "$(uname -m)-apple-macos14.0" -framework SwiftUI Shared/HubHealth.swift Shared/HubHealthTransfer.swift Shared/HubCareCore.swift Shared/DeviceStatus.swift Shared/TimerState.swift Tests/Hub/main.swift -o /tmp/graphite-hub-tests
    /tmp/graphite-hub-tests
    xcrun swiftc -target "$(uname -m)-apple-macos14.0" -framework SwiftUI Shared/HubHealth.swift Shared/HubHealthTransfer.swift Tests/HubPrivacy/main.swift -o /tmp/graphite-hub-privacy-tests
    /tmp/graphite-hub-privacy-tests

Используются только отдельные временные синтетические fixtures. Generic unsigned Release SDK checks on Macintosh Phone and Macintosh Watch: compile project with CODE_SIGNING_ALLOWED=NO and generic iOS Simulator/watchOS Simulator destinations. Developer-signed 0.22 build 19 installation independently verified on physical iPhone and Apple Watch; existing identities/entitlements retained. No actual 0.22 UI launch, runtime health permission/data access, actual migration, or widget/complication placement verified. No distribution or medical claim. The privacy cover was also rendered in a native offscreen Mac host with synthetic content: inactive/background opaque frames matched. No human SUS claim.

Required-reason candidate review: own defaults CA92.1, in-app elapsed 35F9.1, displayed disk space 85F4.1, own files C617.1, user-selected file metadata Phone only 3B52.1. Complete target-by-target review required before distribution; no unsupported tracking/collection declaration. https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitype

Отдельная подписанная локальная сборка 0.23 build 20 установлена на физические iPhone и Apple Watch, что было независимо подтверждено; это не подтверждает запуск, доступ к данным, перенос или фактическое размещение виджетов. Нейтральный исходник не включает частные изображения, профиль подписи или данные.
