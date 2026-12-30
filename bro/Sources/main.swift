import AppKit
import SwiftUI
let graphite=Color(red:0.11,green:0.12,blue:0.13),slate=Color(red:0.19,green:0.20,blue:0.21),paper=Color(red:0.89,green:0.90,blue:0.87)
struct BroView:View {
    var previewConfigOnly=false
    @AppStorage("broDraftV1") var draft=""
    @AppStorage("broChatLinkV1") var link=""
    @AppStorage("assistantDisplayNameV1") var displayName=""
    @AppStorage("assistantLanguageV1") var language=AppLanguage.system
    @AppStorage("assistantEnabledV1") var enabled=true
    @State var nameDraft=""
    @State var config=""
    @State var showConfig=false
    @State var confirmClear=false
    @State var notice="Черновик ещё не отправлен"
    var url:URL?{BroRoute.validated(link)}
    func t(_ value:String)->String{language.text(value)}
    var visibleName:String{AssistantProfile.validatedName(displayName) ?? t("Ассистент")}
    @ViewBuilder var body:some View {
        if previewConfigOnly{configurationPanel}else{
        VStack(alignment:.leading,spacing:12){
            HStack{Image(systemName:"bubble.left.and.bubble.right.fill").font(.title2);VStack(alignment:.leading,spacing:2){Text(visibleName).font(.system(.title2,design:.monospaced).bold()).lineLimit(1);Text("MACINTOSH · LOCAL").font(.system(.caption2,design:.monospaced))};Spacer()
                Text(!enabled ? t("СКРЫТ"):(url == nil ? t("НЕ НАСТРОЕН"):t("ССЫЛКА ГОТОВА"))).font(.system(.caption2,design:.monospaced))
            }
            Divider()
            if !enabled {
                Spacer()
                Text(t("Модуль скрыт. Черновик и ссылка сохранены локально.")).font(.system(.body,design:.monospaced))
                Button(t("Показать ассистента")){enabled=true}
                Button(t("Настройки")){config=link;nameDraft=displayName;showConfig=true}
                Spacer()
            } else {
            Text(t("БЫСТРЫЙ ОТВЕТ")).font(.system(.caption,design:.monospaced))
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible()),GridItem(.flexible())],spacing:6){
                ForEach(BroQuickReply.allCases){reply in Button{draft=t(reply.rawValue);notice="Черновик обновлён, не отправлен."}label:{Text(t(reply.rawValue)).font(.system(size:12,weight:.semibold,design:.monospaced)).frame(maxWidth:.infinity,minHeight:AppLanguage.minimumControlHeight).padding(8).background(slate).overlay(Rectangle().stroke(paper.opacity(0.35),lineWidth:1))}.buttonStyle(.plain).accessibilityLabel(t(reply.rawValue))}
            }
            Text(t("ВАШ ЧЕРНОВИК")).font(.system(.caption,design:.monospaced))
            TextEditor(text:$draft).accessibilityLabel(t("Черновик")).font(.system(size:14,design:.monospaced)).frame(minHeight:110)
                .onChange(of:draft){value in if !BroDraft.valid(value){draft=String(value.prefix(BroDraft.maxCharacters))}}
            HStack{
                Button{copy()}label:{Text(t("Копировать")).frame(minHeight:AppLanguage.minimumControlHeight)}.disabled(draft.isEmpty)
                Button{openChat()}label:{Text(t("Открыть чат")).frame(minHeight:AppLanguage.minimumControlHeight)}.disabled(url==nil)
                Button{copy();openChat()}label:{Text(t("Копировать и открыть")).frame(minHeight:AppLanguage.minimumControlHeight)}.disabled(url==nil || draft.isEmpty)
            }.controlSize(.small)
            HStack{Button(t("Настройки")){config=link;nameDraft=displayName;showConfig=true};Spacer();Button(t("Скрыть модуль")){enabled=false};Button(t("Очистить")){confirmClear=true}}.controlSize(.small)
            Text(t(notice)).font(.system(.caption,design:.monospaced))
            Text(t("Настоящий разговор открывается в ChatGPT. Вставьте черновик и отправьте его сами. Здесь нет входящих сообщений, автоматической отправки или отдельной авторизации.")).font(.caption2)
            }
        }.padding(16).foregroundStyle(paper).background(graphite).preferredColorScheme(.dark).frame(minWidth:450,minHeight:480)
        .sheet(isPresented:$showConfig){configurationPanel}
        .onChange(of:language){value in NSApp.mainMenu?.items.first?.submenu?.items.first?.title=value.text("Завершить Macintosh Assistant")}
        .confirmationDialog(t("Очистить черновик?"),isPresented:$confirmClear){Button(t("Очистить"),role:.destructive){draft="";notice="Черновик очищен."};Button(t("Отмена"),role:.cancel){}}
        }
    }
    var configurationPanel:some View {
            VStack(alignment:.leading,spacing:10){
                Text(t("Настройки ассистента")).font(.system(.headline,design:.monospaced))
                Picker(t("Язык приложения"),selection:$language){ForEach(AppLanguage.allCases){choice in Text(choice.title(in:language)).tag(choice)}}
                TextField(t("Имя (до 32 символов)"),text:$nameDraft)
                Button(t("Имя по умолчанию")){nameDraft=""}
                TextField(t("Ссылка https://chatgpt.com/dots?…"),text:$config)
                Text(t("Только официальная ссылка chatgpt.com/dots с идентификатором чата и сообщения. Хранится локально.")).font(.caption)
                Text(t("Пустая ссылка: ассистент остаётся локальным черновиком. Имя и настройка доступны только в этом приложении.")).font(.caption2)
                HStack{
                    Button(t("Сохранить")){
                        guard (nameDraft.isEmpty || AssistantProfile.validatedName(nameDraft) != nil),(config.isEmpty || BroRoute.validated(config) != nil) else{return}
                        displayName=AssistantProfile.validatedName(nameDraft) ?? "";link=config;notice="Настройки сохранены локально";showConfig=false
                    }.disabled(!(nameDraft.isEmpty || AssistantProfile.validatedName(nameDraft) != nil) || (!config.isEmpty && BroRoute.validated(config)==nil))
                    Button(t("Очистить поле ссылки")){config=""}
                    Button(t("Отмена")){showConfig=false}
                }
            }.padding(16).frame(width:420).foregroundStyle(paper).background(graphite)
    }
    func copy(){
        guard enabled,!draft.isEmpty else{return}
        NSPasteboard.general.clearContents();NSPasteboard.general.setString(draft,forType:.string)
        notice="Черновик скопирован, не отправлен."
    }
    func openChat(){
        guard enabled,let url else{notice="Укажите ссылку на чат.";return}
        notice=NSWorkspace.shared.open(url) ? "Открывается настоящий чат ChatGPT.":"Не удалось открыть ссылку."
    }
}
final class Delegate:NSObject,NSApplicationDelegate{
    var window:NSWindow?
    func applicationDidFinishLaunching(_ note:Notification){
        let w=NSWindow(contentRect:NSRect(x:0,y:0,width:490,height:530),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        w.title="Macintosh Assistant";w.contentView=NSHostingView(rootView:BroView());w.center();w.orderFront(nil);window=w
        let menu=NSMenu();let item=NSMenuItem();menu.addItem(item);let sub=NSMenu();sub.addItem(withTitle:(AppLanguage(rawValue:UserDefaults.standard.string(forKey:"assistantLanguageV1") ?? "") ?? .system).text("Завершить Macintosh Assistant"),action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q");item.submenu=sub;NSApp.mainMenu=menu
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{true}
}
if CommandLine.arguments.contains("--self-test"){
    let synthetic="https://chatgpt.com/dots?id=example~test&message_id=sample_123"
    guard BroRoute.validated(synthetic) != nil,
          BroRoute.validated("https://chatgpt.com.example.org/dots?id=x&message_id=y")==nil,
          BroRoute.validated("http://chatgpt.com/dots?id=x&message_id=y")==nil,
          BroRoute.validated("https://chatgpt.com/dots?id=x&message_id=y&extra=z")==nil,
          BroRoute.validated("https://chatgpt.com/dots?id=x&message_id=y%2Fz")==nil,
          AssistantProfile.defaultName=="Ассистент",AssistantProfile.validatedName("  Партнёр  ")=="Партнёр",
          AssistantProfile.validatedName("bad\nname")==nil,AssistantProfile.validatedName(String(repeating:"x",count:33))==nil,
          AssistantProfile.validConfiguration(name:"Пример",route:""),AssistantProfile.validConfiguration(name:"Пример",route:synthetic),
          !AssistantProfile.validConfiguration(name:"Пример",route:"https://other.example/"),BroQuickReply.allCases.count==6,!BroDraft.valid(String(repeating:"x",count:20001)) else{exit(1)}
    _=NSApplication.shared;NSApp.setActivationPolicy(.prohibited)
    let suiteName="local.macintosh.bro.preview."+UUID().uuidString;guard let suite=UserDefaults(suiteName:suiteName) else{exit(1)}
    func render(config:Bool=false,artifact:String?=nil)->Bool{
        let host=NSHostingController(rootView:BroView(previewConfigOnly:config).defaultAppStorage(suite));host.sizingOptions=[]
        let panel=NSWindow(contentRect:NSRect(x:0,y:0,width:490,height:530),styleMask:[.borderless],backing:.buffered,defer:false);panel.isReleasedWhenClosed=false;panel.contentViewController=host;panel.setContentSize(NSSize(width:490,height:530));host.view.layoutSubtreeIfNeeded()
        guard let rep=host.view.bitmapImageRepForCachingDisplay(in:host.view.bounds),!panel.isVisible else{return false}
        host.view.cacheDisplay(in:host.view.bounds,to:rep)
        if let artifact,CommandLine.arguments.contains("--preview-artifacts"),let data=rep.representation(using:.png,properties:[:]){
            try? data.write(to:URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent(artifact),options:.atomic)
        }
        panel.close();return true
    }
    guard AppLanguage.resolved(.system,preferred:"pl-PL") == .en,AppLanguage.resolved(.system,preferred:"ru-RU") == .ru,AppLanguage.contrast(0.88,0.19)>4.5,AppLanguage.minimumControlHeight>=30,AppLanguage.english.count==45 else{exit(1)}
    for lang in [AppLanguage.ru,.en]{suite.set(lang.rawValue,forKey:"assistantLanguageV1");guard render(artifact:"Synthetic-Assistant-"+lang.rawValue+"-fresh.png"),render(config:true,artifact:"Synthetic-Assistant-"+lang.rawValue+"-settings.png") else{exit(1)}} // no configured link.
    suite.set("Synthetic draft",forKey:"broDraftV1");suite.set(synthetic,forKey:"broChatLinkV1")
    suite.set("Партнёр",forKey:"assistantDisplayNameV1")
    for lang in [AppLanguage.ru,.en]{suite.set(lang.rawValue,forKey:"assistantLanguageV1");guard render() else{exit(1)}}
    suite.set(false,forKey:"assistantEnabledV1")
    for lang in [AppLanguage.ru,.en]{suite.set(lang.rawValue,forKey:"assistantLanguageV1");guard render() else{exit(1)}}
    guard suite.string(forKey:"broDraftV1")=="Synthetic draft",suite.string(forKey:"broChatLinkV1")==synthetic else{exit(1)}
    suite.set(true,forKey:"assistantEnabledV1");for lang in [AppLanguage.ru,.en]{suite.set(lang.rawValue,forKey:"assistantLanguageV1");guard render() else{exit(1)}}
    suite.removePersistentDomain(forName:suiteName)
    print("PASS: RU/EN localized UI, English fallback, readable contrast/control size, generic blank default, validated display name and allowlisted route, optional hidden/re-enabled module preserving synthetic draft and link, actual isolated hidden UI; no links opened, clipboard change/send or real config read.")
    exit(0)
}
let app=NSApplication.shared;let delegate=Delegate();app.delegate=delegate;app.setActivationPolicy(.regular);app.run()
