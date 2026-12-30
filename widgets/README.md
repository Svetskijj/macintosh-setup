# Macintosh Widgets 1.0.2

Отдельное оригинальное графитовое приложение рабочего стола macOS 13+.
CPU — реальная разница агрегированных счётчиков Mach, заряд — IOKit. Нет показателя без доступных данных.
Панель располагается ниже уровня значков рабочего стола; обычные приложения и полноэкранные окна она не перекрывает. Системные виджеты и часы не изменяются.
Меню в строке меню позволяет скрыть/восстановить виджет, включить необязательные ретро-часы (изначально выключены), открыть Workspace Panel («Работа»), Companion и System Care. При наличии приложения с точным ID сначала используется уже запущенный экземпляр. Для развёртывания на другой машине настройте локальные пути в Links либо используйте стандартную регистрацию Launch Services. Ссылки открываются только по нажатию. Нет автозапуска, сетевого мониторинга, специальных разрешений или сборщика данных.
Опрос каждые пять секунд только при видимой незакрытой панели, иначе остановлен. Изолированный тест: build.sh собирает приложение, проверяет подпись и скрытый рендер с синтетическими показателями без запуска ссылок. Сеанс может быть закрыт через меню.

## 1.0.1 icon-only update
Original neutral icon pack semantic extension glyph widgets; Resources/AppIcon.icns is included in bundle and source build. No functional or permission change.

## 1.0.2 universal workspace
The Work button opens only a running or registered app with the exact Workspace Panel identifier, otherwise the an exact-identifier app in the documented generic suite folder. No default external service or URL. Existing clock preference and polling unchanged.
