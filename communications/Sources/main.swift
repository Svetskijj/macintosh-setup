import AppKit
import SwiftUI
import UniformTypeIdentifiers
struct TranscriptRecord:Codable,Equatable {let sender:String;let text:String;let timestamp:String?}
struct Transcript:Codable {let schemaVersion:Int;let messages:[TranscriptRecord]}
enum ImportFormat {
    static let maxBytes=1_048_576,maxRecords=1000,maxDraft=20_000
    enum Problem:Error{case invalid,tooLarge}
    static func decode(_ data:Data,plain:Bool)throws->[TranscriptRecord]{
        guard data.count<=maxBytes else{throw Problem.tooLarge}
        if plain{
            guard let text=String(data:data,encoding:.utf8),text.count<=200_000 else{throw Problem.invalid}
            return [TranscriptRecord(sender:"Текстовый экспорт",text:text,timestamp:nil)]
        }
        let doc=try JSONDecoder().decode(Transcript.self,from:data)
        guard doc.schemaVersion==1,doc.messages.count<=maxRecords,
              doc.messages.allSatisfy({$0.sender.count<=160 && $0.text.count<=20_000 && ($0.timestamp?.count ?? 0)<=80}) else{throw Problem.invalid}
        return doc.messages
    }
    static func append(_ current:String,_ added:String)->String? {let result=current+added;return result.count<=maxDraft ? result:nil}
}
enum Route:String,CaseIterable,Identifiable {
    case telegram,whatsapp,messages,mail
    var id:String{rawValue}
    var title:String{switch self{case .telegram:return "Telegram";case .whatsapp:return "WhatsApp";case .messages:return "Messages";case .mail:return "Mail"}}
    var icon:String{switch self{case .telegram:return "paperplane";case .whatsapp:return "phone.bubble";case .messages:return "message";case .mail:return "envelope"}}
    var ids:[String]{switch self{case .telegram:return ["ru.keepcoder.Telegram","org.telegram.desktop"];case .whatsapp:return ["net.whatsapp.WhatsApp","WhatsApp"];case .messages:return ["com.apple.iChat"];case .mail:return ["com.apple.mail"]}}
    func open()->Bool {
        for id in ids {
            if let app=NSRunningApplication.runningApplications(withBundleIdentifier:id).first(where:{!$0.isTerminated}){app.activate(options:[]);return true}
            if let url=NSWorkspace.shared.urlForApplication(withBundleIdentifier:id),Bundle(url:url)?.bundleIdentifier==id{
                NSWorkspace.shared.openApplication(at:url,configuration:NSWorkspace.OpenConfiguration(),completionHandler:nil);return true
            }
        }
        return false
    }
}
enum EditorStyle:String,CaseIterable,Identifiable{
    case mono="Моно",system="Системный"
    var id:String{rawValue}
}
final class Model:ObservableObject{
    @Published var messages:[TranscriptRecord]=[]
    @Published var notice="Локальный редактор. Нет подключения к аккаунтам."
    @Published var filter=""
    var matches:[(offset:Int,element:TranscriptRecord)]{
        let text=filter.trimmingCharacters(in:.whitespacesAndNewlines)
        return Array(messages.enumerated()).filter{text.isEmpty || $0.element.sender.localizedCaseInsensitiveContains(text) || $0.element.text.localizedCaseInsensitiveContains(text)}
    }
    func importExport(){
        let picker=NSOpenPanel();picker.canChooseFiles=true;picker.canChooseDirectories=false;picker.allowsMultipleSelection=false;picker.allowedContentTypes=[.json,.plainText]
        picker.title="Выберите ваш экспорт переписки"
        picker.message="Будет открыт только выбранный файл. Сообщения не отправляются и не сохраняются после выхода."
        guard picker.runModal() == .OK,let url=picker.url else{return}
        let scoped=url.startAccessingSecurityScopedResource()
        defer{if scoped{url.stopAccessingSecurityScopedResource()}}
        do{
            let info=try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
            guard info.isRegularFile==true,info.isSymbolicLink != true,let size=info.fileSize,size>=0,size<=ImportFormat.maxBytes else{throw ImportFormat.Problem.tooLarge}
            let file=try FileHandle(forReadingFrom:url);defer{try? file.close()}
            let data=try file.read(upToCount:ImportFormat.maxBytes+1) ?? Data()
            let imported=try ImportFormat.decode(data,plain:url.pathExtension.lowercased()=="txt")
            messages=imported;filter="";notice="Открыто записей: \(messages.count). Только локальный предпросмотр."
        }catch{notice="Формат неизвестен или превышен лимит (JSON v1 / UTF-8 TXT, 1 МиБ)."}
    }
    func clearTranscript(){messages=[];filter="";notice="Предпросмотр закрыт"}
    func saveDraft(_ text:String){
        guard text.count<=ImportFormat.maxDraft else{return}
        let picker=NSSavePanel();picker.allowedContentTypes=[.plainText];picker.nameFieldStringValue="Macintosh-draft.txt";picker.title="Сохранить копию черновика"
        guard picker.runModal() == .OK,let url=picker.url else{return}
        do{try Data(text.utf8).write(to:url,options:.atomic);notice="Черновик экспортирован, не отправлен."}catch{notice="Не удалось сохранить черновик"}
    }
}
let graphite=Color(red:0.11,green:0.12,blue:0.13),slate=Color(red:0.19,green:0.20,blue:0.21),paper=Color(red:0.89,green:0.90,blue:0.87)
struct CommunicationsView:View {
    @ObservedObject var model:Model
    @AppStorage("ownDraftV1") var draft=""
    @AppStorage("ownEditorStyleV1") var editorStyle=EditorStyle.mono
    @AppStorage("ownEditorLargeV1") var large=false
    @State var confirmClear=false
    var body:some View {
        VStack(spacing:12){
            HStack{Image(systemName:"bubble.left.and.bubble.right");Text("MACINTOSH COMMUNICATIONS").font(.system(.headline,design:.monospaced));Spacer();Text("OFFLINE").font(.system(.caption,design:.monospaced))}
            HStack{ForEach(Route.allCases){route in Button{model.notice=route.open() ? "Открывается "+route.title:"Приложение не зарегистрировано"}label:{Label(route.title,systemImage:route.icon)}}}.controlSize(.small)
            Divider()
            HStack(alignment:.top,spacing:10){
                VStack(alignment:.leading,spacing:8){
                    HStack{Text("АРХИВ").font(.system(.caption,design:.monospaced));Spacer();Button("Открыть файл"){model.importExport()};Button("Закрыть"){model.clearTranscript()}}
                    TextField("Поиск по открытому файлу",text:$model.filter)
                    ScrollView{
                        LazyVStack(alignment:.leading,spacing:8){
                            if model.messages.isEmpty{Text("Файл не выбран.").foregroundStyle(paper.opacity(0.65))}
                            ForEach(model.matches,id:\.offset){entry in
                                VStack(alignment:.leading,spacing:4){
                                    Text(entry.element.sender).font(.system(.caption,design:.monospaced)).bold()
                                    if let time=entry.element.timestamp{Text(time).font(.caption2)}
                                    Text(entry.element.text).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)
                                }.padding(8).background(slate).overlay(Rectangle().stroke(paper.opacity(0.25),lineWidth:1))
                            }
                        }
                    }
                    Text("Только выбранный файл, без живой переписки.").font(.caption2)
                }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
                Divider()
                VStack(alignment:.leading,spacing:8){
                    Text("ЧЕРНОВИК").font(.system(.caption,design:.monospaced))
                    HStack{Picker("Шрифт",selection:$editorStyle){ForEach(EditorStyle.allCases){Text($0.rawValue).tag($0)}};Toggle("Крупный",isOn:$large)}
                    TextEditor(text:$draft).font(.system(size:large ? 17:13,design:editorStyle == .mono ? .monospaced:.default))
                        .onChange(of:draft){value in if value.count>ImportFormat.maxDraft{draft=String(value.prefix(ImportFormat.maxDraft))}}
                        .frame(minHeight:200)
                    HStack{ForEach(["—","«","»","…","✓","☺"],id:\.self){symbol in Button(symbol){if let value=ImportFormat.append(draft,symbol){draft=value}}.controlSize(.small)}}
                    HStack{Button("Копировать"){NSPasteboard.general.clearContents();NSPasteboard.general.setString(draft,forType:.string)}
                        Button("Сохранить TXT"){model.saveDraft(draft)}
                        ShareLink(item:draft){Text("Поделиться")}.disabled(draft.isEmpty)
                        Button("Очистить"){confirmClear=true}
                    }.controlSize(.small)
                    Text("\(draft.count)/\(ImportFormat.maxDraft) · хранится только здесь, без отдельного шифрования").font(.caption2)
                }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading)
            }
            Text(model.notice).font(.system(.caption,design:.monospaced)).frame(maxWidth:.infinity,alignment:.leading)
        }.padding(16).foregroundStyle(paper).background(graphite).preferredColorScheme(.dark).frame(minWidth:760,minHeight:450)
        .confirmationDialog("Очистить локальный черновик?",isPresented:$confirmClear){Button("Очистить",role:.destructive){draft=""};Button("Отмена",role:.cancel){}}
    }
}
final class Delegate:NSObject,NSApplicationDelegate{
    let model=Model();var window:NSWindow?
    func applicationDidFinishLaunching(_ note:Notification){
        let w=NSWindow(contentRect:NSRect(x:0,y:0,width:850,height:520),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        w.title="Macintosh Communications";w.contentView=NSHostingView(rootView:CommunicationsView(model:model));w.center();w.orderFront(nil);window=w
        let menu=NSMenu();let item=NSMenuItem();menu.addItem(item);let sub=NSMenu();sub.addItem(withTitle:"Завершить Macintosh Communications",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q");item.submenu=sub;NSApp.mainMenu=menu
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{true}
}
if CommandLine.arguments.contains("--self-test"){
    let data=Data("{\"schemaVersion\":1,\"messages\":[{\"sender\":\"Synthetic\",\"text\":\"Hello\",\"timestamp\":null}]}".utf8)
    guard let parsed=try? ImportFormat.decode(data,plain:false),parsed.count==1,parsed[0].text=="Hello",
          (try? ImportFormat.decode(Data("sample".utf8),plain:true))?.first?.text=="sample",
          (try? ImportFormat.decode(Data("{\"schemaVersion\":2,\"messages\":[]}".utf8),plain:false))==nil,
          (try? ImportFormat.decode(Data(repeating:65,count:ImportFormat.maxBytes+1),plain:true))==nil,
          ImportFormat.append(String(repeating:"x",count:ImportFormat.maxDraft),"z")==nil,Route.allCases.count==4 else{exit(1)}
    _=NSApplication.shared;NSApp.setActivationPolicy(.prohibited)
    let suiteName="local.macintosh.communications.preview."+UUID().uuidString;guard let suite=UserDefaults(suiteName:suiteName) else{exit(1)}
    suite.set("Synthetic draft",forKey:"ownDraftV1")
    let model=Model();model.messages=parsed
    let host=NSHostingController(rootView:CommunicationsView(model:model).defaultAppStorage(suite));host.sizingOptions=[]
    let panel=NSWindow(contentRect:NSRect(x:0,y:0,width:850,height:520),styleMask:[.borderless],backing:.buffered,defer:false);panel.isReleasedWhenClosed=false;panel.contentViewController=host;panel.setContentSize(NSSize(width:850,height:520));host.view.layoutSubtreeIfNeeded()
    guard let rep=host.view.bitmapImageRepForCachingDisplay(in:host.view.bounds),!panel.isVisible else{exit(1)}
    host.view.cacheDisplay(in:host.view.bounds,to:rep);panel.close();suite.removePersistentDomain(forName:suiteName)
    print("PASS: synthetic neutral JSON/TXT, limits, draft editor/preview hidden render, no actual messages, apps opened, account access or send.")
    exit(0)
}
let app=NSApplication.shared;let delegate=Delegate();app.delegate=delegate;app.setActivationPolicy(.regular);app.run()
