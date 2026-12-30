import AppKit
import SwiftUI
enum Palette:String,CaseIterable,Identifiable {case graphite="Графит",classic="Монохром",contrast="Контраст"
    var id:String{rawValue}
    var background:Color{switch self{case .graphite:return Color(red:0.11,green:0.12,blue:0.13);case .classic:return Color(white:0.20);case .contrast:return .black}}
    var foreground:Color{self == .contrast ? .white:Color(red:0.89,green:0.90,blue:0.87)}
}
enum Route:String,CaseIterable,Identifiable {
    case native,toolbox,camera,widgets,maintenance,care
    var id:String{rawValue}
    var label:String {switch self{case .native:return "Системные настройки";case .toolbox:return "Toolbox";case .camera:return "Camera";case .widgets:return "Widgets";case .maintenance:return "Maintenance";case .care:return "System Care"}}
    var icon:String {switch self{case .native:return "gearshape";case .toolbox:return "square.grid.2x2";case .camera:return "camera";case .widgets:return "rectangle.grid.1x2";case .maintenance:return "wrench";case .care:return "waveform.path.ecg"}}
    var bundle:String {switch self{case .native:return "com.apple.systempreferences";case .toolbox:return "local.macintosh.toolbox.public";case .camera:return "local.macintosh.camera.public";case .widgets:return "local.macintosh.widgets.public";case .maintenance:return "local.macintosh.maintenance.public";case .care:return "local.macintosh.systemcare.public"}}
    func open()->Bool {
        if let app=NSRunningApplication.runningApplications(withBundleIdentifier:bundle).first(where:{!$0.isTerminated}){app.activate(options:[]);return true}
        guard let url=NSWorkspace.shared.urlForApplication(withBundleIdentifier:bundle),Bundle(url:url)?.bundleIdentifier==bundle else{return false}
        NSWorkspace.shared.openApplication(at:url,configuration:NSWorkspace.OpenConfiguration(),completionHandler:nil);return true
    }
}
struct SettingsView:View {
    @AppStorage("ownPaletteV1") var palette=Palette.graphite
    @AppStorage("ownLargeTypeV1") var large=false
    @AppStorage("ownReduceAnimationV1") var reduce=true
    @State var message="Только настройки этого приложения"
    var body:some View {
        VStack(alignment:.leading,spacing:14){
            HStack{Image(systemName:"gearshape.fill").font(.title2);Text("MACINTOSH SETTINGS").font(.system(.headline,design:.monospaced));Spacer()}
            Divider()
            Text("ОФОРМЛЕНИЕ").font(.system(.caption,design:.monospaced))
            Picker("Палитра",selection:$palette){ForEach(Palette.allCases){Text($0.rawValue).tag($0)}}.pickerStyle(.segmented)
            Toggle("Крупный текст",isOn:$large)
            Toggle("Без анимации",isOn:$reduce)
            Button("Сбросить оформление"){palette = .graphite;large=false;reduce=true}
            Divider()
            Text("ПЕРЕХОДЫ").font(.system(.caption,design:.monospaced))
            ForEach(Route.allCases){route in Button{message=route.open() ? "Открывается "+route.label:"Приложение не зарегистрировано"}label:{HStack{Image(systemName:route.icon);Text(route.label);Spacer();Image(systemName:"arrow.up.right")}}.buttonStyle(.bordered)}
            Text(message).font(.caption)
            Text("Системные настройки открываются штатно и не изменяются этим приложением. Настройки оформления относятся только к этому окну.").font(.caption)
        }.font(.system(size:large ? 17:13,design:.monospaced)).padding(18).foregroundStyle(palette.foreground).background(palette.background)
        .animation(reduce ? nil:.easeInOut(duration:0.2),value:palette).preferredColorScheme(.dark).frame(minWidth:380,minHeight:500)
    }
}
final class Delegate:NSObject,NSApplicationDelegate{
    var window:NSWindow?
    func applicationDidFinishLaunching(_ note:Notification){
        let w=NSWindow(contentRect:NSRect(x:0,y:0,width:400,height:560),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        w.title="Macintosh Settings";w.contentView=NSHostingView(rootView:SettingsView());w.center();w.orderFront(nil);window=w
        let menu=NSMenu();let item=NSMenuItem();menu.addItem(item);let sub=NSMenu();sub.addItem(withTitle:"Завершить Macintosh Settings",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q");item.submenu=sub;NSApp.mainMenu=menu
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{true}
}
if CommandLine.arguments.contains("--self-test"){
    guard Palette.allCases.count==3,Route.native.bundle=="com.apple.systempreferences",Set(Route.allCases.map(\.bundle)).count==Route.allCases.count else{exit(1)}
    _=NSApplication.shared;NSApp.setActivationPolicy(.prohibited)
    let suiteName="local.macintosh.settings.preview."+UUID().uuidString;guard let suite=UserDefaults(suiteName:suiteName) else{exit(1)}
    let host=NSHostingController(rootView:SettingsView().defaultAppStorage(suite));host.sizingOptions=[]
    let panel=NSWindow(contentRect:NSRect(x:0,y:0,width:400,height:560),styleMask:[.borderless],backing:.buffered,defer:false);panel.isReleasedWhenClosed=false;panel.contentViewController=host;panel.setContentSize(NSSize(width:400,height:560));host.view.layoutSubtreeIfNeeded()
    guard let rep=host.view.bitmapImageRepForCachingDisplay(in:host.view.bounds),!panel.isVisible else{exit(1)}
    host.view.cacheDisplay(in:host.view.bounds,to:rep);panel.close();suite.removePersistentDomain(forName:suiteName)
    print("PASS: fixed native routes and hidden actual settings panel; isolated preferences, no links opened.")
    exit(0)
}
let app=NSApplication.shared;let delegate=Delegate();app.delegate=delegate;app.setActivationPolicy(.regular);app.run()
