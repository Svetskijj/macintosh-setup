import AppKit
import SwiftUI
let graphite=Color(red:0.11,green:0.12,blue:0.13),slate=Color(red:0.19,green:0.20,blue:0.21),paper=Color(red:0.89,green:0.90,blue:0.87)
struct BroView:View {
    @AppStorage("broDraftV1") var draft=""
    @AppStorage("broChatLinkV1") var link=""
    @AppStorage("assistantDisplayNameV1") var displayName=AssistantProfile.defaultName
    @AppStorage("assistantEnabledV1") var enabled=true
    @State var nameDraft=AssistantProfile.defaultName
    @State var config=""
    @State var showConfig=false
    @State var confirmClear=false
    @State var notice="Черновик ещё не отправлен"
    var url:URL?{BroRoute.validated(link)}
    var body:some View {
        VStack(alignment:.leading,spacing:12){
            HStack{Image(systemName:"bubble.left.and.bubble.right.fill").font(.title2);VStack(alignment:.leading,spacing:2){Text(AssistantProfile.visibleName(displayName)).font(.system(.title2,design:.monospaced).bold()).lineLimit(1);Text("MACINTOSH · LOCAL").font(.system(.caption2,design:.monospaced))};Spacer()
                Text(!enabled ? "СКРЫТ":(url == nil ? "НЕ НАСТРОЕН":"ССЫЛКА ГОТОВА")).font(.system(.caption2,design:.monospaced))
            }
            Divider()
            if !enabled {
                Spacer()
                Text("Модуль скрыт. Черновик и ссылка сохранены локально.").font(.system(.body,design:.monospaced))
                Button("Показать ассистента"){enabled=true}
                Button("Настройки"){config=link;nameDraft=displayName;showConfig=true}
                Spacer()
            } else {
            Text("БЫСТРЫЙ ОТВЕТ").font(.system(.caption,design:.monospaced))
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible()),GridItem(.flexible())],spacing:6){
                ForEach(BroQuickReply.allCases){reply in Button{draft=reply.rawValue;notice="Черновик обновлён, не отправлен."}label:{Text(reply.rawValue).font(.system(size:12,weight:.semibold,design:.monospaced)).frame(maxWidth:.infinity).padding(10).background(slate).overlay(Rectangle().stroke(paper.opacity(0.35),lineWidth:1))}.buttonStyle(.plain)}
            }
            Text("ВАШ ЧЕРНОВИК").font(.system(.caption,design:.monospaced))
            TextEditor(text:$draft).font(.system(size:14,design:.monospaced)).frame(minHeight:110)
                .onChange(of:draft){value in if !BroDraft.valid(value){draft=String(value.prefix(BroDraft.maxCharacters))}}
            HStack{
                Button("Копировать"){copy()}.disabled(draft.isEmpty)
                Button("Открыть чат"){openChat()}.disabled(url==nil)
                Button("Копировать и открыть"){copy();openChat()}.disabled(url==nil || draft.isEmpty)
            }.controlSize(.small)
            HStack{Button("Настройки"){config=link;nameDraft=displayName;showConfig=true};Spacer();Button("Скрыть модуль"){enabled=false};Button("Очистить"){confirmClear=true}}.controlSize(.small)
            Text(notice).font(.system(.caption,design:.monospaced))
            Text("Настоящий разговор открывается в ChatGPT. Вставьте черновик и отправьте его сами. Здесь нет входящих сообщений, автоматической отправки или отдельной авторизации.").font(.caption2)
            }
        }.padding(16).foregroundStyle(paper).background(graphite).preferredColorScheme(.dark).frame(minWidth:390,minHeight:455)
        .sheet(isPresented:$showConfig){
            VStack(alignment:.leading,spacing:10){
                Text("Настройки ассистента").font(.system(.headline,design:.monospaced))
                TextField("Имя (до 32 символов)",text:$nameDraft)
                TextField("Ссылка https://chatgpt.com/dots?…",text:$config)
                Text("Только официальная ссылка chatgpt.com/dots с идентификатором чата и сообщения. Хранится локально.").font(.caption)
                Text("Пустая ссылка: ассистент остаётся локальным черновиком. Имя и настройка доступны только в этом приложении.").font(.caption2)
                HStack{
                    Button("Сохранить"){
                        guard AssistantProfile.validConfiguration(name:nameDraft,route:config),let name=AssistantProfile.validatedName(nameDraft) else{return}
                        displayName=name;link=config;notice="Настройки сохранены локально";showConfig=false
                    }.disabled(!AssistantProfile.validConfiguration(name:nameDraft,route:config))
                    Button("Очистить поле ссылки"){config=""}
                    Button("Отмена"){showConfig=false}
                }
            }.padding(16).frame(width:420).foregroundStyle(paper).background(graphite)
        }
        .confirmationDialog("Очистить черновик?",isPresented:$confirmClear){Button("Очистить",role:.destructive){draft="";notice="Черновик очищен."};Button("Отмена",role:.cancel){}}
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
        let w=NSWindow(contentRect:NSRect(x:0,y:0,width:430,height:490),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        w.title="Macintosh Assistant";w.contentView=NSHostingView(rootView:BroView());w.center();w.orderFront(nil);window=w
        let menu=NSMenu();let item=NSMenuItem();menu.addItem(item);let sub=NSMenu();sub.addItem(withTitle:"Завершить Macintosh Assistant",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q");item.submenu=sub;NSApp.mainMenu=menu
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
    func render()->Bool{
        let host=NSHostingController(rootView:BroView().defaultAppStorage(suite));host.sizingOptions=[]
        let panel=NSWindow(contentRect:NSRect(x:0,y:0,width:430,height:490),styleMask:[.borderless],backing:.buffered,defer:false);panel.isReleasedWhenClosed=false;panel.contentViewController=host;panel.setContentSize(NSSize(width:430,height:490));host.view.layoutSubtreeIfNeeded()
        guard let rep=host.view.bitmapImageRepForCachingDisplay(in:host.view.bounds),!panel.isVisible else{return false}
        host.view.cacheDisplay(in:host.view.bounds,to:rep);panel.close();return true
    }
    guard render() else{exit(1)} // Fresh default: no configured link.
    suite.set("Synthetic draft",forKey:"broDraftV1");suite.set(synthetic,forKey:"broChatLinkV1")
    suite.set("Партнёр",forKey:"assistantDisplayNameV1")
    guard render() else{exit(1)}
    suite.set(false,forKey:"assistantEnabledV1")
    guard render(),suite.string(forKey:"broDraftV1")=="Synthetic draft",suite.string(forKey:"broChatLinkV1")==synthetic else{exit(1)}
    suite.set(true,forKey:"assistantEnabledV1");guard render() else{exit(1)}
    suite.removePersistentDomain(forName:suiteName)
    print("PASS: generic blank default, validated display name and allowlisted route, optional hidden/re-enabled module preserving synthetic draft and link, actual isolated hidden UI; no links opened, clipboard change/send or real config read.")
    exit(0)
}
let app=NSApplication.shared;let delegate=Delegate();app.delegate=delegate;app.setActivationPolicy(.regular);app.run()
