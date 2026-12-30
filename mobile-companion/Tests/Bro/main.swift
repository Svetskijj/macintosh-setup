import Foundation
precondition(BroRoute.validated("https://chatgpt.com/dots?id=example~test&message_id=sample_123") != nil)
precondition(BroRoute.validated("https://chatgpt.com.example.org/dots?id=x&message_id=y") == nil)
precondition(BroRoute.validated("http://chatgpt.com/dots?id=x&message_id=y") == nil)
precondition(BroRoute.validated("https://chatgpt.com/dots?id=x&message_id=y&extra=z") == nil)
precondition(BroRoute.validated("https://chatgpt.com/dots?id=x&message_id=y%2Fz") == nil)
precondition(BroRoute.validated("https://chatgpt.com/dots?id=x&message_id=y#x") == nil)
precondition(BroDraft.valid(String(repeating:"x",count:20000)))
precondition(!BroDraft.valid(String(repeating:"x",count:20001)))
print("PASS: synthetic exact host/path/query allowlist and draft cap, no actual URL or messages.")
let legacy="https://chatgpt.com/dots?id=example~test&message_id=sample_123"
for choice in AssistantRoute.publicChoices{precondition(AssistantRoute.validated(choice.url) != nil)}
precondition(AssistantRoute.validated(legacy) != nil)
for bad in [
 "http://chatgpt.com/","https://chatgpt.com.example.invalid/","https://evil.invalid/",
 "https://chatgpt.com@evil.invalid/","https://user:pass@chatgpt.com/",
 "https://chatgpt.com:443/","https://chatgpt.com/?prompt=secret","https://chatgpt.com/#a",
 "https://chatgpt.com/redirect","https://chatgpt.com/%2f","https://chatgpt.com/?",
 "https://gemini.google.com/app?prompt=secret","https://www.copilot.com/?login=1",
 "https://chatgpt.com/dots?id=x&message_id=y&redirect=z","https://chatgpt.com/dots?id=x&message_id=y%0A",
 "https://chatgpt.com\\@evil.invalid/"," https://chatgpt.com/","https://chatgpt.com/\n"
]{precondition(AssistantRoute.validated(bad)==nil,bad)}
precondition(AssistantPreferences.displayName("")=="Ассистент")
precondition(AssistantPreferences.validatedName("  Мой помощник  ")=="Мой помощник")
precondition(AssistantPreferences.validatedName("Бро")=="Бро")
precondition(AssistantPreferences.validatedName("bad\u{202e}")==nil)
precondition(AssistantPreferences.validatedName(String(repeating:"я",count:33))==nil)
precondition(!AssistantPreferences.visible("automatic",legacyRoute:"",hasDraft:false))
precondition(AssistantPreferences.visible("automatic",legacyRoute:legacy,hasDraft:false))
precondition(AssistantPreferences.visible("automatic",legacyRoute:"",hasDraft:true))
precondition(!AssistantPreferences.visible("hidden",legacyRoute:legacy,hasDraft:true))
precondition(AssistantPreferences.visible("shown",legacyRoute:"",hasDraft:false))
precondition(!AssistantPreferences.visible("unknown",legacyRoute:legacy,hasDraft:true))
precondition(AssistantPreferences.destination(.bro,visible:false) == .settings)
precondition(AssistantPreferences.destination(.bro,visible:true) == .bro)
precondition(AssistantPreferences.destination(.calendar,visible:false) == .calendar)
let suite="MacintoshAssistantSynthetic-"+UUID().uuidString
let defaults=UserDefaults(suiteName:suite)!
defer{defaults.removePersistentDomain(forName:suite)}
precondition(!AssistantPreferences.visible(in:defaults))
defaults.set(legacy,forKey:AssistantPreferences.routeKey)
defaults.set("synthetic draft",forKey:AssistantPreferences.draftKey)
precondition(AssistantPreferences.visible(in:defaults))
defaults.set("hidden",forKey:AssistantPreferences.visibilityKey)
precondition(!AssistantPreferences.visible(in:defaults))
precondition(defaults.string(forKey:AssistantPreferences.routeKey)==legacy)
precondition(defaults.string(forKey:AssistantPreferences.draftKey)=="synthetic draft")
print("PASS: optional default, explicit preference precedence, legacy migration and no modification, strict HTTPS public entry allowlist, generic route guard, local display name.")
