import Foundation

// Only key layout and immediate commands; no text context, buffers or history.
enum GKLanguage:String,CaseIterable {case en="EN",ru="RU"}
enum GKShift:Equatable {case off,once,caps}
enum GKMode:Equatable {case letters,numbers,symbols}
enum GKCommand:Equatable {case insert(String),delete,nextKeyboard,none}
enum GKKey:Hashable {
    case character(String),shift,language,numberMode,space,delete,returnKey,globe,symbolPage
    var isCharacter:Bool {if case .character=self{return true};return false}
}
struct GKLayout {
    var language:GKLanguage = .ru
    var shift:GKShift = .off
    var mode:GKMode = .letters
    private func chars(_ text:String)->[GKKey] {text.map{.character(String($0))}}
    var rows:[[GKKey]] {
        switch mode {
        case .letters:
            let letters:[[GKKey]]
            switch language {
            case .en: letters=["qwertyuiop","asdfghjkl","zxcvbnm"].map(chars)
            case .ru: letters=["йцукенгшщзхъ","фывапролджэ","ячсмитьбюё"].map(chars)
            }
            return [letters[0],letters[1],[.shift]+letters[2]+[.delete],[.language,.numberMode,.globe,.space,.returnKey]]
        case .numbers:
            return [chars("1234567890"),chars("-/:;()₽&@"),[.symbolPage]+chars(".,?!'\"")+[.delete],[.language,.numberMode,.globe,.space,.returnKey]]
        case .symbols:
            return [chars("[]{}#%^*+="),chars("_\\|~<>€$£"),[.symbolPage]+chars(".,?!§•")+[.delete],[.language,.numberMode,.globe,.space,.returnKey]]
        }
    }
    func title(_ key:GKKey)->String {
        switch key {
        case .character(let text):return mode == .letters && shift != .off ? text.uppercased():text
        case .shift:return shift == .caps ? "⇪":"⇧"
        case .language:return language.rawValue
        case .numberMode:return mode == .letters ? "123":"АБВ"
        case .space:return language == .ru ? "пробел":"space"
        case .delete:return "⌫"
        case .returnKey:return "↵"
        case .globe:return "◎"
        case .symbolPage:return mode == .numbers ? "#+=":"123"
        }
    }
    func label(_ key:GKKey)->String {
        switch key {
        case .shift:return shift == .caps ? "Верхний регистр закреплён":shift == .once ? "Одна заглавная буква":"Верхний регистр"
        case .language:return language == .ru ? "Русский. Переключить на английский":"English. Switch to Russian"
        case .numberMode:return mode == .letters ? "Цифры":"Буквы"
        case .space:return "Пробел"
        case .delete:return "Удалить предыдущий символ"
        case .returnKey:return "Новая строка"
        case .globe:return "Следующая клавиатура"
        case .symbolPage:return mode == .numbers ? "Другие символы":"Цифры"
        case .character:return title(key)
        }
    }
    mutating func press(_ key:GKKey)->GKCommand {
        switch key {
        case .character:
            guard rows.flatMap({$0}).contains(key) else{return .none}
            let text=title(key)
            if mode == .letters && shift == .once {shift = .off}
            return .insert(text)
        case .shift:
            guard mode == .letters else{return .none}
            switch shift {case .off:shift = .once;case .once:shift = .caps;case .caps:shift = .off}
        case .language:language=language == .ru ? .en:.ru;shift = .off
        case .numberMode:mode=mode == .letters ? .numbers:.letters;shift = .off
        case .symbolPage:
            if mode != .letters {mode=mode == .numbers ? .symbols:.numbers}
        case .space:return .insert(" ")
        case .delete:return .delete
        case .returnKey:return .insert("\n")
        case .globe:return .nextKeyboard
        }
        return .none
    }
}
