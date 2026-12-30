import Foundation
enum AppLanguage:String,CaseIterable,Identifiable,Codable {
    case system,ru,en
    var id:String{rawValue}
    static func resolved(_ choice:AppLanguage,preferred:String)->AppLanguage {choice == .system ? (preferred.lowercased().split(whereSeparator:{$0=="-" || $0=="_"}).first=="ru" ? .ru:.en):choice}
    var effective:AppLanguage {Self.resolved(self,preferred:Locale.preferredLanguages.first ?? "en")}
    func text(_ russian:String)->String {effective == .ru ? russian:(Self.english[russian] ?? russian)}
    func title(in language:AppLanguage)->String {
        switch self{case .system:return language.text("Системный");case .ru:return language.text("Русский");case .en:return language.text("Английский")}
    }
    static let minimumControlHeight:Double=30
    static func contrast(_ foreground:Double,_ background:Double)->Double {
        func linear(_ x:Double)->Double{x<=0.04045 ? x/12.92:pow((x+0.055)/1.055,2.4)}
        let a=linear(foreground),b=linear(background)
        return (max(a,b)+0.05)/(min(a,b)+0.05)
    }
    static let english:[String:String]=[
        "Системный":"System",
        "Русский":"Russian",
        "Английский":"English",
        "Ассистент":"Assistant",
        "СКРЫТ":"HIDDEN",
        "НЕ НАСТРОЕН":"NOT CONFIGURED",
        "ССЫЛКА ГОТОВА":"LINK READY",
        "Модуль скрыт. Черновик и ссылка сохранены локально.":"The module is hidden. Draft and link are kept locally.",
        "Показать ассистента":"Show assistant",
        "Настройки":"Settings",
        "БЫСТРЫЙ ОТВЕТ":"QUICK REPLY",
        "Да":"Yes",
        "Нет":"No",
        "Готово":"Done",
        "Проверяй":"Check it",
        "Продолжай":"Continue",
        "Подожди":"Wait",
        "Черновик обновлён, не отправлен.":"Draft updated, not sent.",
        "ВАШ ЧЕРНОВИК":"YOUR DRAFT",
        "Копировать":"Copy",
        "Открыть чат":"Open chat",
        "Копировать и открыть":"Copy and open",
        "Скрыть модуль":"Hide module",
        "Очистить":"Clear",
        "Настоящий разговор открывается в ChatGPT. Вставьте черновик и отправьте его сами. Здесь нет входящих сообщений, автоматической отправки или отдельной авторизации.":"The real conversation opens in ChatGPT. Paste your draft and send it yourself. This app has no incoming messages, automatic sending or separate sign-in.",
        "Настройки ассистента":"Assistant settings",
        "Имя (до 32 символов)":"Name (up to 32 characters)",
        "Ссылка https://chatgpt.com/dots?…":"Link https://chatgpt.com/dots?…",
        "Только официальная ссылка chatgpt.com/dots с идентификатором чата и сообщения. Хранится локально.":"Only an official chatgpt.com/dots link with chat and message IDs. Stored locally.",
        "Пустая ссылка: ассистент остаётся локальным черновиком. Имя и настройка доступны только в этом приложении.":"Leave the link empty to use a local draft only. Name and settings stay in this app.",
        "Сохранить":"Save",
        "Настройки сохранены локально":"Settings saved locally",
        "Очистить поле ссылки":"Clear link field",
        "Отмена":"Cancel",
        "Очистить черновик?":"Clear draft?",
        "Черновик очищен.":"Draft cleared.",
        "Черновик ещё не отправлен":"Draft not sent",
        "Черновик скопирован, не отправлен.":"Draft copied, not sent.",
        "Укажите ссылку на чат.":"Configure a chat link.",
        "Открывается настоящий чат ChatGPT.":"Opening the real ChatGPT chat.",
        "Не удалось открыть ссылку.":"Could not open link.",
        "Завершить Macintosh Assistant":"Quit Macintosh Assistant",
        "Язык приложения":"App language",
        "Имя по умолчанию":"Default name",
        "Черновик":"Draft",
    ]
}
