import Foundation

// Only key layout and immediate commands; no text context, buffers or history.
enum GKLanguage:String,CaseIterable {case en="EN",ru="RU"}
enum GKShift:Equatable {case off,once,caps}
enum GKMode:Equatable {case letters,numbers,symbols}
enum GKCommand:Equatable {case insert(String),delete,nextKeyboard,none}
enum GKKey:Hashable {
    case character(String),shift,language,numberMode,space,delete,returnKey,globe,symbolPage,selectRU,selectEN,selectNumbers,selectSymbols
    var isCharacter:Bool {if case .character=self{return true};return false}
}
struct GKLayout:Equatable {
    var language:GKLanguage = .ru
    var shift:GKShift = .off
    var mode:GKMode = .letters
    private func chars(_ text:String)->[GKKey] {text.map{.character(String($0))}}
    var tabs:[GKKey] {
        let pages:[GKKey]=[.selectRU,.selectEN,.selectNumbers,.selectSymbols]
        return mode == .letters && language == .ru ? pages+[.character("\u{0451}"),.character("\u{044a}")]:pages
    }
    func active(_ key:GKKey)->Bool {
        switch key {
        case .selectRU:return mode == .letters && language == .ru
        case .selectEN:return mode == .letters && language == .en
        case .selectNumbers:return mode == .numbers
        case .selectSymbols:return mode == .symbols
        case .shift:return shift != .off
        default:return false
        }
    }
    func weight(_ key:GKKey)->Double {
        switch key {case .space:return 4.0;case .returnKey:return 1.6;case .shift,.delete:return 1.25;case .numberMode:return 1.45;case .globe:return 1.15;default:return 1}
    }
    var rows:[[GKKey]] {
        switch mode {
        case .letters:
            let letters:[[GKKey]]
            switch language {
            case .en: letters=["qwertyuiop","asdfghjkl","zxcvbnm"].map(chars)
            case .ru: letters=["йцукенгшщзх","фывапролджэ","ячсмитьбю"].map(chars)
            }
            return [letters[0],letters[1],[.shift]+letters[2]+[.delete],[.globe,.numberMode,.space,.returnKey]]
        case .numbers:
            return [chars("1234567890"),chars("-/:;()₽&@"),[.symbolPage]+chars(".,?!'\"")+[.delete],[.globe,.numberMode,.space,.returnKey]]
        case .symbols:
            return [chars("[]{}#%^*+="),chars("_\\|~<>€$£"),[.symbolPage]+chars(".,?!§•")+[.delete],[.globe,.numberMode,.space,.returnKey]]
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
        case .selectRU:return "\u{0420}\u{0423}\u{0421}"
        case .selectEN:return "ENG"
        case .selectNumbers:return "123"
        case .selectSymbols:return "#+="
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
        case .selectRU:return "Russian letters"
        case .selectEN:return "English letters"
        case .selectNumbers:return "Numbers"
        case .selectSymbols:return "Symbols"
        case .character:return title(key)
        }
    }
    mutating func press(_ key:GKKey)->GKCommand {
        switch key {
        case .character:
            guard (rows.flatMap({$0})+tabs).contains(key) else{return .none}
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
        case .selectRU:language = .ru;mode = .letters;shift = .off
        case .selectEN:language = .en;mode = .letters;shift = .off
        case .selectNumbers:mode = .numbers;shift = .off
        case .selectSymbols:mode = .symbols;shift = .off
        }
        return .none
    }
}
