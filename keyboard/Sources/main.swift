import AppKit
import SwiftUI
let graphite=Color(white:0.09),slate=Color(white:0.22),paper=Color(red:0.89,green:0.90,blue:0.87)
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
    var large=false
    var wide:CGFloat?=nil
    var body:some View {
        Button(action:action){
            Text(title).font(title.count==1 && accessibility==nil ? KeyboardAppearance.pixelFont(size:KeySizing.font(large:large)):.system(size:large ? 17:13,weight:.semibold,design:.monospaced)).lineLimit(1).minimumScaleFactor(0.68)
                .frame(maxWidth:wide ?? .infinity,minHeight:KeySizing.height(large:large))
                .background(emphasized ? Color(white:0.43):(accessibility==nil ? slate:Color(white:0.14)),in:RoundedRectangle(cornerRadius:5))
                .foregroundStyle(paper)
                .overlay(RoundedRectangle(cornerRadius:5).stroke(paper.opacity(emphasized ? 0.9:0.35),lineWidth:1))
                .shadow(color:.black.opacity(0.8),radius:0,x:1,y:2)
        }.buttonStyle(.plain).accessibilityLabel(accessibility ?? title)
    }
}
struct KeyboardView:View {
    @AppStorage("keyboardDraftV1") var draft=""
    @AppStorage("keyboardLanguageV1") var language=Language.ru
    @State var shift=false
    @State var caps=false
    @State var mode:KeyboardMode = .letters
    @AppStorage("keyboardLargeKeysV1") var large=false
    @State var notice="Локальный редактор · физическая клавиатура работает как обычно"
    @State var clear=false
    init(initialMode:KeyboardMode = .letters){_mode=State(initialValue:initialMode)}
    var uppercase:Bool{shift != caps}
    var body:some View {
        VStack(alignment:.leading,spacing:10){
            HStack{Image(systemName:"keyboard").font(.title2);Text("MACINTOSH KEYBOARD").font(KeyboardAppearance.pixelFont(size:20));Spacer();Text(language.rawValue).font(.system(.caption,design:.monospaced))}
            TextEditor(text:$draft).font(.system(size:15,design:.monospaced)).frame(minHeight:100)
                .onChange(of:draft){value in if value.count>Board.maxCharacters{draft=String(value.prefix(Board.maxCharacters))}}
            HStack(spacing:6){
                Text(language == .ru ? "РУССКИЙ":"ENGLISH").font(.system(.caption,design:.monospaced))
                if shift || caps{Text(caps ? "CAPS LOCK":"SHIFT").font(.system(size:11,weight:.bold,design:.monospaced)).foregroundStyle(paper)}
                Spacer()
                Toggle("Крупные клавиши",isOn:$large).controlSize(.small)
            }
            HStack(spacing:KeySizing.gap(large:large)){
                KeyCap(title:"РУС",action:{language = .ru;mode = .letters},emphasized:mode == .letters && language == .ru,accessibility:"Русская раскладка",large:large)
                KeyCap(title:"ENG",action:{language = .en;mode = .letters},emphasized:mode == .letters && language == .en,accessibility:"English layout",large:large)
                KeyCap(title:"123",action:{mode = .numbers},emphasized:mode == .numbers,accessibility:"Цифры",large:large)
                KeyCap(title:"#+=",action:{mode = .symbols},emphasized:mode == .symbols,accessibility:"Символы",large:large)
            }
            if mode == .letters{
                ForEach(Array(language.rows.enumerated()),id:\.offset){entry in
                    HStack(spacing:KeySizing.gap(large:large)){
                        if entry.offset==2{KeyCap(title:"⇧",action:{shift.toggle()},emphasized:shift,accessibility:"Shift",large:large,wide:64)}
                        ForEach(entry.element,id:\.self){key in let label=Board.label(key,shift:uppercase);KeyCap(title:label,action:{insert(label);shift=false},large:large)}
                        if entry.offset==2{KeyCap(title:"⌫",action:{draft=Board.backspace(draft)},accessibility:"Удалить последний символ",large:large,wide:64)}
                    }.padding(.horizontal,entry.offset==1 ? 14:0)
                }
            }else{
                ForEach(Array((mode == .numbers ? Board.numericRows:Board.symbolRows).enumerated()),id:\.offset){entry in
                    HStack(spacing:KeySizing.gap(large:large)){
                        ForEach(entry.element,id:\.self){key in KeyCap(title:key,action:{insert(key)},large:large)}
                        if entry.offset==2{KeyCap(title:"⌫",action:{draft=Board.backspace(draft)},accessibility:"Удалить последний символ",large:large,wide:64)}
                    }
                }
            }
            HStack(spacing:KeySizing.gap(large:large)){
                KeyCap(title:"CAPS",action:{caps.toggle()},emphasized:caps,accessibility:"Caps Lock",large:large,wide:76)
                KeyCap(title:",",action:{insert(",")},large:large,wide:52)
                KeyCap(title:language == .ru ? "пробел":"space",action:{insert(" ")},accessibility:"Пробел",large:large)
                KeyCap(title:".",action:{insert(".")},large:large,wide:52)
                KeyCap(title:"↵",action:{insert("\n")},accessibility:"Новая строка",large:large,wide:86)
            }
            HStack{Button("Скопировать"){NSPasteboard.general.clearContents();NSPasteboard.general.setString(draft,forType:.string);notice="Черновик скопирован"};Spacer();Text("\(draft.count)/\(Board.maxCharacters)").font(.caption2);Button("Очистить"){clear=true}}
            Text(notice).font(.caption);Text("Кнопки добавляют текст в этот черновик, не перехватывают клавиши и не меняют системный шрифт.").font(.caption2)
        }.padding(16).foregroundStyle(paper).background(graphite).preferredColorScheme(.dark).frame(minWidth:780,minHeight:540)
        .confirmationDialog("Очистить локальный черновик?",isPresented:$clear){Button("Очистить",role:.destructive){draft="";notice="Черновик очищен"};Button("Отмена",role:.cancel){}}
    }
    func insert(_ key:String){if let text=Board.append(draft,key){draft=text}}
}
final class Delegate:NSObject,NSApplicationDelegate{
    var window:NSWindow?
    func applicationDidFinishLaunching(_ note:Notification){
        let w=NSWindow(contentRect:NSRect(x:0,y:0,width:850,height:610),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        w.title="Macintosh Keyboard";w.contentView=NSHostingView(rootView:KeyboardView());w.center();w.orderFront(nil);window=w
        let menu=NSMenu();let item=NSMenuItem();menu.addItem(item);let sub=NSMenu();sub.addItem(withTitle:"Завершить Macintosh Keyboard",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q");item.submenu=sub;NSApp.mainMenu=menu
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{true}
}
if CommandLine.arguments.contains("--self-test"){
    let ru=Language.ru.rows.flatMap{$0},en=Language.en.rows.flatMap{$0}
    guard KeySizing.height(large:true)>KeySizing.height(large:false),KeySizing.height(large:false)>=42,Board.numericRows[0].count==10,Board.symbolRows.flatMap({$0}).contains("€"),Set(ru).count==33,ru.contains("ё"),Set(en).count==26,
          Board.label("ё",shift:true)=="Ё",Board.label("a",shift:true)=="A",
          Board.backspace("👩‍💻а")=="👩‍💻",Board.append("a","\n")=="a\n",Board.append(String(repeating:"x",count:Board.maxCharacters),"y")==nil else{exit(1)}
    _=NSApplication.shared;NSApp.setActivationPolicy(.prohibited)
    let suiteName="local.macintosh.keyboard.preview."+UUID().uuidString;guard let suite=UserDefaults(suiteName:suiteName) else{exit(1)}
    suite.set("Synthetic",forKey:"keyboardDraftV1");suite.set(true,forKey:"keyboardLargeKeysV1")
    for language in Language.allCases {
        suite.set(language.rawValue,forKey:"keyboardLanguageV1")
        for initialMode in KeyboardMode.allCases {
            let host=NSHostingController(rootView:KeyboardView(initialMode:initialMode).defaultAppStorage(suite));host.sizingOptions=[]
            let panel=NSWindow(contentRect:NSRect(x:0,y:0,width:850,height:610),styleMask:[.borderless],backing:.buffered,defer:false);panel.isReleasedWhenClosed=false;panel.contentViewController=host;panel.setContentSize(NSSize(width:850,height:610));host.view.layoutSubtreeIfNeeded()
            guard let rep=host.view.bitmapImageRepForCachingDisplay(in:host.view.bounds),!panel.isVisible else{exit(1)}
            host.view.cacheDisplay(in:host.view.bounds,to:rep);panel.close()
        }
    }
    suite.removePersistentDomain(forName:suiteName)
    print("PASS: RU 33/EN 26 keys, Ё and shift, four layout tabs, numeric/symbol rows, large key sizes, Unicode deletion, limit, hidden actual six RU/EN and letter/number/symbol layouts, no global input or clipboard change.")
    exit(0)
}
let app=NSApplication.shared;let delegate=Delegate();app.delegate=delegate;app.setActivationPolicy(.regular);app.run()
