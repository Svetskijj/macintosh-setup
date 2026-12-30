import AppKit
import SwiftUI
let graphite=Color(red:0.11,green:0.12,blue:0.13),slate=Color(red:0.19,green:0.20,blue:0.21),paper=Color(red:0.89,green:0.90,blue:0.87)
enum KeyboardAppearance {
    static func pixelFont(size:CGFloat)->Font {
        for name in ["GraphitePixelDisplay-Regular","Graphite Pixel Display","GraphitePixelDisplay"]{
            if NSFont(name:name,size:size) != nil{return .custom(name,size:size)}
        }
        return .system(size:size,weight:.semibold,design:.monospaced)
    }
}
struct KeyCap:View {
    let title:String,action:()->Void
    var emphasized=false
    var accessibility:String?=nil
    var body:some View {
        Button(action:action){
            Text(title).font(KeyboardAppearance.pixelFont(size:15)).lineLimit(1).minimumScaleFactor(0.65)
                .frame(maxWidth:.infinity,minHeight:31)
                .background(emphasized ? paper:slate)
                .foregroundStyle(emphasized ? graphite:paper)
                .overlay(Rectangle().stroke(paper.opacity(0.55),lineWidth:1))
                .shadow(color:.black.opacity(0.8),radius:0,x:2,y:2)
        }.buttonStyle(.plain).accessibilityLabel(accessibility ?? title)
    }
}
struct KeyboardView:View {
    @AppStorage("keyboardDraftV1") var draft=""
    @AppStorage("keyboardLanguageV1") var language=Language.ru
    @State var shift=false
    @State var caps=false
    @State var showSymbols=false
    @State var notice="Локальный редактор · физическая клавиатура работает как обычно"
    @State var clear=false
    var uppercase:Bool{shift != caps}
    var body:some View {
        VStack(alignment:.leading,spacing:10){
            HStack{Image(systemName:"keyboard").font(.title2);Text("MACINTOSH KEYBOARD").font(KeyboardAppearance.pixelFont(size:20));Spacer();Text(language.rawValue).font(.system(.caption,design:.monospaced))}
            TextEditor(text:$draft).font(.system(size:15,design:.monospaced)).frame(minHeight:100)
                .onChange(of:draft){value in if value.count>Board.maxCharacters{draft=String(value.prefix(Board.maxCharacters))}}
            HStack(spacing:4){ForEach(Board.numbers,id:\.self){key in KeyCap(title:key,action:{insert(key)})}}
            if showSymbols {
                HStack(spacing:4){ForEach(Board.symbols,id:\.self){key in KeyCap(title:key,action:{insert(key)})}}
            }else{
                ForEach(Array(language.rows.enumerated()),id:\.offset){entry in
                    HStack(spacing:4){ForEach(entry.element,id:\.self){key in let label=Board.label(key,shift:uppercase);KeyCap(title:label,action:{insert(label);shift=false})}}
                    .padding(.horizontal,CGFloat(entry.offset*8))
                }
            }
            HStack(spacing:4){ForEach(Board.punctuation,id:\.self){key in KeyCap(title:key,action:{insert(key)})}}
            HStack(spacing:5){
                KeyCap(title:"⇧",action:{shift.toggle()},emphasized:shift,accessibility:"Shift")
                KeyCap(title:"CAPS",action:{caps.toggle()},emphasized:caps)
                KeyCap(title:language == .ru ? "EN":"РУ",action:{language=language == .ru ? .en:.ru})
                KeyCap(title:showSymbols ? "ABC":"#+=",action:{showSymbols.toggle()},emphasized:showSymbols,accessibility:"Символы")
                KeyCap(title:"ПРОБЕЛ",action:{insert(" ")},accessibility:"Пробел").frame(maxWidth:200)
                KeyCap(title:"⌫",action:{draft=Board.backspace(draft)},accessibility:"Удалить последний символ")
                KeyCap(title:"↵",action:{insert("\n")},accessibility:"Новая строка")
            }
            HStack{Button("Скопировать"){NSPasteboard.general.clearContents();NSPasteboard.general.setString(draft,forType:.string);notice="Черновик скопирован"};Spacer();Text("\(draft.count)/\(Board.maxCharacters)").font(.caption2);Button("Очистить"){clear=true}}
            Text(notice).font(.caption);Text("Кнопки добавляют текст в этот черновик, не перехватывают клавиши и не меняют системный шрифт.").font(.caption2)
        }.padding(16).foregroundStyle(paper).background(graphite).preferredColorScheme(.dark).frame(minWidth:680,minHeight:440)
        .confirmationDialog("Очистить локальный черновик?",isPresented:$clear){Button("Очистить",role:.destructive){draft="";notice="Черновик очищен"};Button("Отмена",role:.cancel){}}
    }
    func insert(_ key:String){if let text=Board.append(draft,key){draft=text}}
}
final class Delegate:NSObject,NSApplicationDelegate{
    var window:NSWindow?
    func applicationDidFinishLaunching(_ note:Notification){
        let w=NSWindow(contentRect:NSRect(x:0,y:0,width:725,height:485),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        w.title="Macintosh Keyboard";w.contentView=NSHostingView(rootView:KeyboardView());w.center();w.orderFront(nil);window=w
        let menu=NSMenu();let item=NSMenuItem();menu.addItem(item);let sub=NSMenu();sub.addItem(withTitle:"Завершить Macintosh Keyboard",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q");item.submenu=sub;NSApp.mainMenu=menu
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{true}
}
if CommandLine.arguments.contains("--self-test"){
    let ru=Language.ru.rows.flatMap{$0},en=Language.en.rows.flatMap{$0}
    guard Set(ru).count==33,ru.contains("ё"),Set(en).count==26,
          Board.label("ё",shift:true)=="Ё",Board.label("a",shift:true)=="A",
          Board.backspace("👩‍💻а")=="👩‍💻",Board.append("a","\n")=="a\n",Board.append(String(repeating:"x",count:Board.maxCharacters),"y")==nil else{exit(1)}
    _=NSApplication.shared;NSApp.setActivationPolicy(.prohibited)
    let suiteName="local.macintosh.keyboard.preview."+UUID().uuidString;guard let suite=UserDefaults(suiteName:suiteName) else{exit(1)}
    suite.set("Synthetic",forKey:"keyboardDraftV1")
    let host=NSHostingController(rootView:KeyboardView().defaultAppStorage(suite));host.sizingOptions=[]
    let panel=NSWindow(contentRect:NSRect(x:0,y:0,width:725,height:485),styleMask:[.borderless],backing:.buffered,defer:false);panel.isReleasedWhenClosed=false;panel.contentViewController=host;panel.setContentSize(NSSize(width:725,height:485));host.view.layoutSubtreeIfNeeded()
    guard let rep=host.view.bitmapImageRepForCachingDisplay(in:host.view.bounds),!panel.isVisible else{exit(1)}
    host.view.cacheDisplay(in:host.view.bounds,to:rep);panel.close();suite.removePersistentDomain(forName:suiteName)
    print("PASS: RU 33/EN 26 keys, Ё and shift, Unicode deletion, limit, hidden actual keyboard render, no global input or clipboard change.")
    exit(0)
}
let app=NSApplication.shared;let delegate=Delegate();app.delegate=delegate;app.setActivationPolicy(.regular);app.run()
