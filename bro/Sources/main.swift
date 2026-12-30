import AppKit
import SwiftUI
let graphite=Color(red:0.11,green:0.12,blue:0.13),slate=Color(red:0.19,green:0.20,blue:0.21),paper=Color(red:0.89,green:0.90,blue:0.87)
struct BroView:View {
    @AppStorage("broDraftV1") var draft=""
    @AppStorage("broChatLinkV1") var link=""
    @State var config=""
    @State var showConfig=false
    @State var confirmClear=false
    @State var notice="Черновик ещё не отправлен"
    var url:URL?{BroRoute.validated(link)}
    var body:some View {
        VStack(alignment:.leading,spacing:12){
            HStack{Image(systemName:"bubble.left.and.bubble.right.fill").font(.title2);VStack(alignment:.leading,spacing:2){Text("БРО").font(.system(.title2,design:.monospaced).bold());Text("MACINTOSH · АДАМ").font(.system(.caption2,design:.monospaced))};Spacer()
                Text(url == nil ? "НЕ НАСТРОЕН":"ССЫЛКА ГОТОВА").font(.system(.caption2,design:.monospaced))
            }
            Divider()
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
            HStack{Button("Настроить чат"){config=link;showConfig=true};Spacer();Button("Очистить"){confirmClear=true}}.controlSize(.small)
            Text(notice).font(.system(.caption,design:.monospaced))
            Text("Настоящий разговор открывается в ChatGPT. Вставьте черновик и отправьте его сами. Здесь нет входящих сообщений, автоматической отправки или отдельной авторизации.").font(.caption2)
        }.padding(16).foregroundStyle(paper).background(graphite).preferredColorScheme(.dark).frame(minWidth:390,minHeight:455)
        .sheet(isPresented:$showConfig){
            VStack(alignment:.leading,spacing:10){
                Text("Ссылка на ваш чат").font(.system(.headline,design:.monospaced))
                TextField("https://chatgpt.com/dots?…",text:$config)
                Text("Только официальная ссылка chatgpt.com/dots с идентификатором чата и сообщения. Хранится локально.").font(.caption)
                HStack{Button("Сохранить"){if BroRoute.validated(config) != nil{link=config;notice="Ссылка сохранена локально";showConfig=false}}.disabled(BroRoute.validated(config)==nil);Button("Удалить ссылку"){link="";config="";showConfig=false};Button("Отмена"){showConfig=false}}
            }.padding(16).frame(width:420).foregroundStyle(paper).background(graphite)
        }
        .confirmationDialog("Очистить черновик?",isPresented:$confirmClear){Button("Очистить",role:.destructive){draft="";notice="Черновик очищен."};Button("Отмена",role:.cancel){}}
    }
    func copy(){
        guard !draft.isEmpty else{return}
        NSPasteboard.general.clearContents();NSPasteboard.general.setString(draft,forType:.string)
        notice="Черновик скопирован, не отправлен."
    }
    func openChat(){
        guard let url else{notice="Укажите ссылку на чат.";return}
        notice=NSWorkspace.shared.open(url) ? "Открывается настоящий чат ChatGPT.":"Не удалось открыть ссылку."
    }
}
final class Delegate:NSObject,NSApplicationDelegate{
    var window:NSWindow?
    func applicationDidFinishLaunching(_ note:Notification){
        let w=NSWindow(contentRect:NSRect(x:0,y:0,width:430,height:490),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        w.title="Macintosh Бро";w.contentView=NSHostingView(rootView:BroView());w.center();w.orderFront(nil);window=w
        let menu=NSMenu();let item=NSMenuItem();menu.addItem(item);let sub=NSMenu();sub.addItem(withTitle:"Завершить Бро",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q");item.submenu=sub;NSApp.mainMenu=menu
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
          BroQuickReply.allCases.count==6,!BroDraft.valid(String(repeating:"x",count:20001)) else{exit(1)}
    _=NSApplication.shared;NSApp.setActivationPolicy(.prohibited)
    let suiteName="local.macintosh.bro.preview."+UUID().uuidString;guard let suite=UserDefaults(suiteName:suiteName) else{exit(1)}
    suite.set("Synthetic draft",forKey:"broDraftV1");suite.set(synthetic,forKey:"broChatLinkV1")
    let host=NSHostingController(rootView:BroView().defaultAppStorage(suite));host.sizingOptions=[]
    let panel=NSWindow(contentRect:NSRect(x:0,y:0,width:430,height:490),styleMask:[.borderless],backing:.buffered,defer:false);panel.isReleasedWhenClosed=false;panel.contentViewController=host;panel.setContentSize(NSSize(width:430,height:490));host.view.layoutSubtreeIfNeeded()
    guard let rep=host.view.bitmapImageRepForCachingDisplay(in:host.view.bounds),!panel.isVisible else{exit(1)}
    host.view.cacheDisplay(in:host.view.bounds,to:rep);panel.close();suite.removePersistentDomain(forName:suiteName)
    print("PASS: synthetic allowlisted route, invalid-host/extra-query rejection, draft limits, actual hidden Bro UI; no links opened, copy/send or real config read.")
    exit(0)
}
let app=NSApplication.shared;let delegate=Delegate();app.delegate=delegate;app.setActivationPolicy(.regular);app.run()
