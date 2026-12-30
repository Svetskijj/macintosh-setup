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

// Keep legacy "bro" route and storage keys so upgrades do not lose user data.
// New users opt in: neither a name, account, nor external URL is preconfigured.
enum AssistantPreferences {
    static let defaultName="Ассистент"
    static let nameKey="mobileAssistantNameV1"
    static let visibilityKey="mobileAssistantVisibilityV1"
    static let routeKey="mobileBroRouteV1"
    static let draftKey="mobileBroDraftV1"
    static let maxNameCharacters=32
    static func validatedName(_ raw:String)->String? {
        let cleaned=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !cleaned.isEmpty,cleaned.count<=maxNameCharacters,cleaned.utf8.count<=128,
              raw.unicodeScalars.allSatisfy({!CharacterSet.controlCharacters.contains($0) && $0.properties.generalCategory != .format}) else{return nil}
        return cleaned
    }
    static func displayName(_ raw:String)->String{validatedName(raw) ?? defaultName}
    // An explicit choice wins. Otherwise existing valid legacy route/draft
    // remains discoverable; untouched installs are hidden.
    static func visible(_ mode:String,legacyRoute:String,hasDraft:Bool)->Bool {
        switch mode {
        case "shown":return true
        case "hidden":return false
        default:return mode=="automatic" && (AssistantRoute.validated(legacyRoute) != nil || hasDraft)
        }
    }
    static func visible(in defaults:UserDefaults)->Bool {
        visible(defaults.string(forKey:visibilityKey) ?? "automatic",
                legacyRoute:defaults.string(forKey:routeKey) ?? "",
                hasDraft:!(defaults.string(forKey:draftKey) ?? "").isEmpty)
    }
    static func destination(_ requested:MobileRoute,visible:Bool)->MobileRoute{
        requested == .bro && !visible ? .settings:requested
    }
}
enum AssistantRoute {
    // Official public entry points only; no arbitrary hosts, conversation paths,
    // credentials, ports, fragments, redirects or query parameters. Existing
    // strict /dots links remain accepted for users who choose them.
    static let publicChoices:[(name:String,url:String)]=[
        ("ChatGPT","https://chatgpt.com/"),
        ("Gemini","https://gemini.google.com/"),
        ("Copilot","https://www.copilot.com/")
    ]
    static func validated(_ raw:String)->URL? {
        guard raw.count<=2000,raw==raw.trimmingCharacters(in:.whitespacesAndNewlines),
              raw.unicodeScalars.allSatisfy({!CharacterSet.controlCharacters.contains($0)}),
              !raw.contains("\\"),let c=URLComponents(string:raw),
              c.scheme=="https",c.user==nil,c.password==nil,c.port==nil,c.fragment==nil else{return nil}
        if let legacy=BroRoute.validated(raw){return legacy}
        guard c.percentEncodedQuery==nil,c.percentEncodedPath=="" || c.percentEncodedPath=="/" else{return nil}
        guard publicChoices.contains(where:{URLComponents(string:$0.url)?.host==c.host}) else{return nil}
        return c.url
    }
}
