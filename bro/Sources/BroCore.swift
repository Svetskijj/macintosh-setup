import Foundation
enum BroRoute {
    static func validated(_ raw:String)->URL? {
        guard raw.count<=2000,let c=URLComponents(string:raw),c.scheme=="https",c.host=="chatgpt.com",
              c.user==nil,c.password==nil,c.port==nil,c.path=="/dots",c.fragment==nil,
              let items=c.queryItems,items.count==2,Set(items.map(\.name))==Set(["id","message_id"]),
              items.allSatisfy({item in
                  guard let value=item.value,!value.isEmpty,value.count<=512 else{return false}
                  return value.utf8.allSatisfy{(65...90).contains($0)||(97...122).contains($0)||(48...57).contains($0)||[45,95,126].contains($0)}
              }) else{return nil}
        return c.url
    }
}
enum BroQuickReply:String,CaseIterable,Identifiable {
    case yes="Да",no="Нет",done="Готово",check="Проверяй",continueWork="Продолжай",wait="Подожди"
    var id:String{rawValue}
}
enum BroDraft {
    static let maxCharacters=20_000
    static func valid(_ text:String)->Bool {text.count<=maxCharacters}
}

enum AssistantProfile {
    static let defaultName="Ассистент"
    static func validatedName(_ text:String)->String? {
        let value=text.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !value.isEmpty,value.count<=32,!value.unicodeScalars.contains(where:{CharacterSet.controlCharacters.contains($0)}) else{return nil}
        return value
    }
    static func visibleName(_ text:String)->String {validatedName(text) ?? defaultName}
    static func validConfiguration(name:String,route:String)->Bool {validatedName(name) != nil && (route.isEmpty || BroRoute.validated(route) != nil)}
}
