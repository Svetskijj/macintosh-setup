import Foundation
enum Language:String,CaseIterable,Identifiable {case ru="РУ",en="EN"
    var id:String{rawValue}
    var rows:[[String]]{
        switch self{
        case .ru:return ["й ц у к е н г ш щ з х ъ","ф ы в а п р о л д ж э","я ч с м и т ь б ю ё"].map{$0.split(separator:" ").map(String.init)}
        case .en:return ["q w e r t y u i o p","a s d f g h j k l","z x c v b n m"].map{$0.split(separator:" ").map(String.init)}
        }
    }
}
enum KeyboardMode:String,CaseIterable {case letters,numbers,symbols}
enum KeySizing {
    static func height(large:Bool)->Double {large ? 54:43}
    static func font(large:Bool)->Double {large ? 21:17}
    static func gap(large:Bool)->Double {large ? 6:5}
}
enum Board {
    static let maxCharacters=20_000
    static let numbers=["1","2","3","4","5","6","7","8","9","0"]
    static let punctuation=[".",",","!","?","—",":",";","(",")","«","»"]
    static let symbols=["@","#","$","%","^","&","*","+","=","/","_","-"]
    static let numericRows=[["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"], ["-", "/", ":", ";", "(", ")", "₽", "&", "@"], [".", ",", "?", "!", "'", "\"", "…", "—"]]
    static let symbolRows=[["[", "]", "{", "}", "#", "%", "^", "*", "+", "="], ["_", "\\", "|", "~", "<", ">", "€", "$", "£", "¥"], [".", ",", "?", "!", "§", "•", "°", "«", "»", "×", "÷"]]
    static func label(_ key:String,shift:Bool)->String{shift ? key.uppercased():key}
    static func append(_ text:String,_ key:String)->String?{let next=text+key;return next.count<=maxCharacters ? next:nil}
    static func backspace(_ text:String)->String{String(text.dropLast())}
}
