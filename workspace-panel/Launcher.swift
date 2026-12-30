import Foundation
import AppKit
import SwiftUI

// No discovery of arbitrary applications, accounts, files, usage history or device data.
// Local manifest is generated separately from already reviewed user-owned Finder aliases.
enum Category: String, Codable, CaseIterable {
    case daily, wb, health, tools, communication, media
    var title: String {
        switch self {
        case .daily: return "Повседневное"
        case .wb: return "Работа"
        case .health: return "Здоровье"
        case .tools: return "Утилиты"
        case .communication: return "Общение"
        case .media: return "Медиа"
        }
    }
}
enum EntryKind: String, Codable { case appAlias, webLocation }
struct LauncherEntry: Codable, Identifiable, Equatable {
    let id: String
    let label: String
    let category: Category
    let kind: EntryKind
    let relativePath: String
    let icon: String
    let expectedBundleID: String?
    let expectedTargetPath: String?
    let expectedURL: String?
}
struct LauncherManifest: Codable { let version: Int; let entries: [LauncherEntry] }

enum LauncherError: LocalizedError {
    case invalidManifest, invalidEntry, missingAlias, wrongTarget, unsupportedURL, duplicate
    var errorDescription: String? {
        switch self {
        case .invalidManifest: return "Локальная карта ярлыков отсутствует или некорректна."
        case .invalidEntry: return "Некорректный локальный ярлык."
        case .missingAlias: return "Ярлык недоступен. Исходное приложение не изменено."
        case .wrongTarget: return "Цель ярлыка изменилась. Обновите карту перед запуском."
        case .unsupportedURL: return "Непроверенный адрес. Переход не выполнен."
        case .duplicate: return "Дублирующийся ярлык."
        }
    }
}
struct LauncherResolver {
    let root: URL
    static let maxEntries = 250
    static func safeRelative(_ path: String) -> Bool {
        let components=path.split(separator:"/",omittingEmptySubsequences:false)
        return !path.hasPrefix("/") && components.count>=1 && components.count<=2 && components.allSatisfy{ !$0.isEmpty && $0 != "." && $0 != ".." && !$0.hasPrefix(".") && !$0.contains("\\") && !$0.contains(":") && !$0.contains("\0") }
    }
    static func safeGlyph(_ value:String)->Bool { !value.isEmpty && value.count<=60 && value.utf8.allSatisfy{ (97...122).contains($0) || (48...57).contains($0) || $0==45 } }
    static func safeWeb(_ value:String)->URL? {
        guard let c=URLComponents(string:value), c.scheme=="https", let host=c.host, !host.isEmpty, c.user==nil,c.password==nil,c.port==nil,c.query==nil,c.fragment==nil, let url=c.url else{return nil}
        return url
    }
    static func loadManifest(at file:URL) throws -> LauncherManifest {
        let data=try Data(contentsOf:file,options:.mappedIfSafe)
        guard data.count<512_000,let raw=try JSONSerialization.jsonObject(with:data) as? [String:Any],Set(raw.keys)==["version","entries"],let items=raw["entries"] as? [[String:Any]] else{throw LauncherError.invalidManifest}
        let mandatory:Set<String>=["id","label","category","kind","relativePath","icon"]
        let optional:Set<String>=["expectedBundleID","expectedTargetPath","expectedURL"]
        guard items.allSatisfy({mandatory.isSubset(of:Set($0.keys)) && Set($0.keys).isSubset(of:mandatory.union(optional))}) else{throw LauncherError.invalidManifest}
        let m=try JSONDecoder().decode(LauncherManifest.self,from:data)
        try validate(m);return m
    }
    static func validate(_ m:LauncherManifest) throws {
        guard m.version==1, m.entries.count<=maxEntries else{throw LauncherError.invalidManifest}
        var ids=Set<String>(), rels=Set<String>(), apps=Set<String>(), urls=Set<String>()
        for e in m.entries {
            guard !e.id.isEmpty, !e.label.isEmpty,e.label.count<=90,safeRelative(e.relativePath),safeGlyph(e.icon) else{throw LauncherError.invalidEntry}
            guard ids.insert(e.id).inserted,rels.insert(e.relativePath.precomposedStringWithCanonicalMapping).inserted else{throw LauncherError.duplicate}
            switch e.kind {
            case .appAlias:
                guard let b=e.expectedBundleID,!b.isEmpty,let p=e.expectedTargetPath,p.hasPrefix("/"),p.hasSuffix(".app"),e.expectedURL==nil,!e.relativePath.lowercased().hasSuffix(".webloc") else{throw LauncherError.invalidEntry}
                guard apps.insert(b).inserted else{throw LauncherError.duplicate}
            case .webLocation:
                guard let u=e.expectedURL,safeWeb(u) != nil,e.relativePath.lowercased().hasSuffix(".webloc"),e.expectedBundleID==nil,e.expectedTargetPath==nil else{throw LauncherError.unsupportedURL}
                guard urls.insert(u).inserted else{throw LauncherError.duplicate}
            }
        }
    }
    func resolve(_ e:LauncherEntry) throws -> URL {
        guard Self.safeRelative(e.relativePath) else{throw LauncherError.invalidEntry}
        let base=root.resolvingSymlinksInPath().standardizedFileURL
        let alias=base.appendingPathComponent(e.relativePath).standardizedFileURL
        let p=alias.resolvingSymlinksInPath().standardizedFileURL.path
        guard p.hasPrefix(base.path+"/"),p==alias.path,FileManager.default.fileExists(atPath:p) else{throw LauncherError.missingAlias}
        switch e.kind {
        case .appAlias:
            guard (try alias.resourceValues(forKeys:[.isAliasFileKey])).isAliasFile == true else{throw LauncherError.missingAlias}
            let dest=try URL(resolvingAliasFileAt:alias,options:[.withoutUI,.withoutMounting]).resolvingSymlinksInPath().standardizedFileURL
            guard dest.pathExtension=="app",FileManager.default.fileExists(atPath:dest.path),dest.path==e.expectedTargetPath,Bundle(url:dest)?.bundleIdentifier==e.expectedBundleID else{throw LauncherError.wrongTarget}
            return dest
        case .webLocation:
            guard alias.pathExtension.lowercased()=="webloc", let expected=e.expectedURL,let url=Self.safeWeb(expected),let d=try PropertyListSerialization.propertyList(from:Data(contentsOf:alias),format:nil) as? [String:Any],Set(d.keys)==["URL"],d["URL"] as? String==expected else{throw LauncherError.unsupportedURL}
            return url
        }
    }
}

struct DockFavorites {
    static let maxCount = 8
    static let preferredIcons = ["macintosh-focus", "calendar", "notes", "clock", "calculator", "settings", "photos", "camera", "reminders"]
    static func defaults(_ entries:[LauncherEntry])->[String] {
        Array(preferredIcons.compactMap { icon in entries.first { $0.kind == .appAlias && $0.icon == icon }?.id }.prefix(maxCount))
    }
    static func validated(_ ids:[String], entries:[LauncherEntry])->[String] {
        let eligible=Set(entries.filter{$0.kind == .appAlias}.map(\.id))
        var seen=Set<String>()
        return Array(ids.filter{eligible.contains($0) && seen.insert($0).inserted}.prefix(maxCount))
    }
    static func toggled(_ id:String, ids:[String], entries:[LauncherEntry])->[String] {
        var safe=validated(ids,entries:entries)
        if let i=safe.firstIndex(of:id){safe.remove(at:i)}
        else if safe.count<maxCount && entries.contains(where:{$0.id==id && $0.kind == .appAlias}){safe.append(id)}
        return safe
    }
    static func frame(in visible:NSRect, height:CGFloat=110)->NSRect {
        let width=min(800,max(0,visible.width-32))
        let h=min(height,max(0,visible.height-24))
        return NSRect(x:visible.midX-width/2,y:visible.minY+12,width:width,height:h)
    }
}
@MainActor final class LauncherModel: ObservableObject {
    @Published var entries:[LauncherEntry]
    @Published var allSpaces=true
    @Published var message:String
    @Published private(set) var dockIDs:[String]
    @Published var dockEnabled:Bool {didSet{prefs?.set(dockEnabled,forKey:"graphiteDockEnabledV1");onDock?(dockEnabled)}}
    private let prefs:UserDefaults?
    var onDock:((Bool)->Void)?
    var onShowMain:(()->Void)?
    let resolver:LauncherResolver
    let iconDirectory:URL
    let demo:Bool
    var onHide:(()->Void)?
    var onSpaces:((Bool)->Void)?
    init(entries:[LauncherEntry],root:URL,icons:URL,demo:Bool=false,message:String="",prefs:UserDefaults?=nil){
        self.entries=entries;self.resolver=LauncherResolver(root:root);self.iconDirectory=icons;self.demo=demo;self.message=message;self.prefs=prefs
        dockEnabled=prefs?.bool(forKey:"graphiteDockEnabledV1") ?? false
        dockIDs=DockFavorites.validated(prefs?.stringArray(forKey:"graphiteDockFavoritesV1") ?? DockFavorites.defaults(entries),entries:entries)
    }
    var favorites:[LauncherEntry] {dockIDs.compactMap{id in entries.first{$0.id==id}}}
    func toggleFavorite(_ id:String){dockIDs=DockFavorites.toggled(id,ids:dockIDs,entries:entries);prefs?.set(dockIDs,forKey:"graphiteDockFavoritesV1")}
    func resetFavorites(){dockIDs=DockFavorites.defaults(entries);prefs?.set(dockIDs,forKey:"graphiteDockFavoritesV1")}
    func image(_ name:String)->NSImage? {guard LauncherResolver.safeGlyph(name) else{return nil};return NSImage(contentsOf:iconDirectory.appendingPathComponent(name+".png"))}
    func launch(_ entry:LauncherEntry){
        // The only call that opens an application/site: an explicit user button.
        guard !demo else{message="Демо: приложение не открывается.";return}
        do {let target=try resolver.resolve(entry);let ok=NSWorkspace.shared.open(target);message=ok ? "Открыто: \(entry.label)" : "Открытие не удалось."}
        catch {message=(error as? LauncherError)?.errorDescription ?? "Не удалось проверить ярлык."}
    }
    func spaces(_ value:Bool){allSpaces=value;onSpaces?(value)}
}
struct LauncherView:View {
    @ObservedObject var model:LauncherModel
    @State private var selected:Category?
    init(model:LauncherModel){self.model=model;_selected=State(initialValue:model.demo ? nil:.daily)}
    @State private var query=""
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    private let graphite=Color(red:0.105,green:0.105,blue:0.105)
    private var filtered:[LauncherEntry] {model.entries.filter{(selected==nil || $0.category==selected) && (query.isEmpty || $0.label.localizedCaseInsensitiveContains(query))}}
    var body:some View {
        VStack(spacing:10){
            HStack(spacing:8){
                Image(systemName:"square.grid.2x2").font(.system(size:15,weight:.semibold))
                Text("MACINTOSH  WORKSPACE").font(.system(size:15,weight:.bold,design:.monospaced))
                Spacer();Text("\(model.entries.count) ярл.").font(.system(size:11,design:.monospaced)).foregroundStyle(.secondary)
                Button(action:{model.dockEnabled.toggle()}){Image(systemName:"dock.rectangle").font(.system(size:15))}.buttonStyle(.plain).help("Graphite Dock").accessibilityLabel(model.dockEnabled ? "Скрыть Graphite Dock" : "Показать Graphite Dock")
                Button(action:{model.onHide?()}){Image(systemName:"minus.circle").font(.system(size:15))}.buttonStyle(.plain).help("Скрыть панель").accessibilityLabel("Скрыть панель")
            }
            if model.demo { categoryBar } else { ScrollView(.horizontal,showsIndicators:false){categoryBar} }
            HStack(spacing:8){Image(systemName:"magnifyingglass");if model.demo{Text("Найти приложение").foregroundStyle(.secondary);Spacer()}else{TextField("Найти приложение",text:$query).textFieldStyle(.plain);if !query.isEmpty{Button("×"){query=""}.buttonStyle(.plain)}}}.padding(9).background(Color.white.opacity(0.055),in:RoundedRectangle(cornerRadius:7))
            if model.demo { grid(Array(filtered.prefix(12))) ; Spacer(minLength:0) } else { ScrollView { grid(filtered).padding(.bottom,1) } }
            HStack{Text(model.message.isEmpty ? "Только проверенные ярлыки • открываются по нажатию" : model.message).font(.system(size:11,design:.monospaced)).lineLimit(1).foregroundStyle(.secondary);Spacer();if model.demo{Text("Все Spaces • ВКЛ").font(.system(size:10,design:.monospaced))}else{Toggle("Все Spaces",isOn:Binding(get:{model.allSpaces},set:{model.spaces($0)})).toggleStyle(.switch).controlSize(.small).font(.system(size:10))}}
        }.padding(14).foregroundStyle(Color(white:0.93)).background(graphite).frame(width:720,height:370)
    }
    private var categoryBar:some View { HStack(spacing:7){categoryButton(nil,"Все");ForEach(Category.allCases,id:\.self){c in categoryButton(c,c.title)}} }
    private func grid(_ entries:[LauncherEntry])->some View {
        LazyVGrid(columns:Array(repeating:GridItem(.flexible(),spacing:8),count:6),spacing:8){
            ForEach(entries){entry in Button(action:{model.launch(entry)}){VStack(spacing:5){
                if let image=model.image(entry.icon){Image(nsImage:image).resizable().interpolation(.none).scaledToFit().frame(width:44,height:44)}else{Image(systemName:"square.dashed").font(.system(size:25)).frame(width:44,height:44)}
                Text(entry.label).font(.system(size:12,weight:.medium)).lineLimit(2).multilineTextAlignment(.center).frame(height:32)
            }.frame(maxWidth:.infinity).padding(.vertical,7).background(Color.white.opacity(0.055),in:RoundedRectangle(cornerRadius:8))}.buttonStyle(.plain).help(entry.label) .accessibilityLabel("Открыть \(entry.label)").contextMenu{if entry.kind == .appAlias {Button(model.dockIDs.contains(entry.id) ? "Убрать из Graphite Dock" : "Добавить в Graphite Dock"){model.toggleFavorite(entry.id)}.disabled(!model.dockIDs.contains(entry.id) && model.dockIDs.count>=DockFavorites.maxCount)}}}
        }
    }
    private func categoryButton(_ category:Category?,_ name:String)->some View {
        Button(action:{if reduceMotion{selected=category}else{withAnimation(.easeInOut(duration:0.16)){selected=category}}}){
            Text(name).font(.system(size:12,weight:.medium)).padding(.horizontal,9).padding(.vertical,7).background(selected==category ? Color.white.opacity(0.24):Color.white.opacity(0.055),in:RoundedRectangle(cornerRadius:6))
        }.buttonStyle(.plain).accessibilityAddTraits(selected==category ? .isSelected:[])
    }
}
struct DockTile:View {
    @ObservedObject var model:LauncherModel
    let entry:LauncherEntry
    @State private var hovered=false
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    var body:some View {
        Button{model.launch(entry)} label:{
            VStack(spacing:3){
                Group{if let icon=model.image(entry.icon){Image(nsImage:icon).resizable().interpolation(.none).scaledToFit()}else{Image(systemName:"square.dashed").font(.system(size:26))}}.frame(width:36,height:36).scaleEffect(hovered && !reduceMotion ? 1.14 : 1)
                Text(entry.label).font(.system(size:11,weight:.semibold)).lineLimit(2).multilineTextAlignment(.center).frame(height:30)
            }.frame(width:74,height:84).background(hovered ? Color(white:0.25):Color(white:0.13),in:RoundedRectangle(cornerRadius:7)).contentShape(Rectangle())
        }.buttonStyle(.plain).help(entry.label).accessibilityLabel("Открыть "+entry.label)
        .onHover{inside in if reduceMotion{hovered=inside}else{withAnimation(.easeOut(duration:0.13)){hovered=inside}}}
        .contextMenu{Button("Убрать из Graphite Dock"){model.toggleFavorite(entry.id)}}
    }
}
struct GraphiteDockView:View {
    @ObservedObject var model:LauncherModel
    private var tiles:some View {HStack(spacing:5){ForEach(model.favorites){DockTile(model:model,entry:$0)};if model.favorites.isEmpty{Text("Добавьте ярлыки").font(.system(size:11,design:.monospaced)).padding(8)}}}
    var body:some View {
        HStack(spacing:8){
            Button{model.onShowMain?()} label:{Image(systemName:"square.grid.2x2").font(.system(size:19,weight:.medium)).frame(width:44,height:84)}.buttonStyle(.plain).help("Все ярлыки • настройка избранного в контекстном меню").accessibilityLabel("Все ярлыки")
            Divider().frame(height:45)
            if model.demo { tiles } else { ScrollView(.horizontal,showsIndicators:false){tiles} }
            Divider().frame(height:45)
            if model.demo {Image(systemName:"ellipsis.circle").font(.system(size:18)).frame(width:44,height:84)} else {Menu{Button("Настроить избранное"){model.onShowMain?()};Button("Восстановить стандартные ярлыки"){model.resetFavorites()};Button("Скрыть Graphite Dock"){model.dockEnabled=false}} label:{Image(systemName:"ellipsis.circle").font(.system(size:18)).frame(width:44,height:84)}
                .menuStyle(.borderlessButton).menuIndicator(.hidden).accessibilityLabel("Настройки Graphite Dock")}
        }.padding(9).foregroundStyle(Color(white:0.93)).background(Color(white:0.09),in:RoundedRectangle(cornerRadius:12)).overlay(RoundedRectangle(cornerRadius:12).stroke(Color(white:0.4),lineWidth:1)).padding(2)
    }
}
final class WorkspacePanel:NSPanel {override var canBecomeKey:Bool{true};override var canBecomeMain:Bool{true}}
@MainActor final class AppDelegate:NSObject,NSApplicationDelegate,NSWindowDelegate {
    var panel:WorkspacePanel?;var dockPanel:NSPanel?;var dockMenu:NSMenuItem?;var status:NSStatusItem?;var model:LauncherModel?
    let manifestURL:URL;let root:URL;let icons:URL
    init(manifest:URL,root:URL,icons:URL){self.manifestURL=manifest;self.root=root;self.icons=icons}
    func applicationDidFinishLaunching(_ notification:Notification){
        let entries=(try? LauncherResolver.loadManifest(at:manifestURL).entries) ?? []
        let msg=entries.isEmpty ? "Локальная карта отсутствует. Ярлыки не сканируются автоматически." : ""
        let model=LauncherModel(entries:entries,root:root,icons:icons,message:msg,prefs:.standard);self.model=model
        let p=WorkspacePanel(contentRect:NSRect(x:0,y:0,width:720,height:370),styleMask:[.titled,.closable,.fullSizeContentView,.nonactivatingPanel],backing:.buffered,defer:false)
        p.title="Macintosh Workspace";p.titleVisibility = .hidden;p.titlebarAppearsTransparent=true;p.isMovableByWindowBackground=true;p.hidesOnDeactivate=false;p.isReleasedWhenClosed=false;p.level = .floating;p.collectionBehavior=[.canJoinAllSpaces,.fullScreenAuxiliary];p.delegate=self
        p.contentView=NSHostingView(rootView:LauncherView(model:model));self.panel=p
        if let frame=NSScreen.main?.visibleFrame{p.setFrameOrigin(NSPoint(x:frame.minX+22,y:frame.minY+24))}
        model.onHide={[weak self] in self?.hidePanel()};model.onSpaces={[weak self] value in self?.panel?.collectionBehavior=value ? [.canJoinAllSpaces,.fullScreenAuxiliary]:[];self?.dockPanel?.collectionBehavior=value ? [.canJoinAllSpaces,.ignoresCycle,.fullScreenNone]:[.ignoresCycle,.fullScreenNone]}
        model.onDock={[weak self] enabled in self?.setDock(enabled)}
        model.onShowMain={[weak self] in self?.panel?.orderFrontRegardless()}
        let item=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength);item.button?.title="MAC";item.button?.font=NSFont.monospacedSystemFont(ofSize:11,weight:.bold)
        let menu=NSMenu();menu.addItem(NSMenuItem(title:"Показать / скрыть Macintosh Workspace",action:#selector(togglePanel),keyEquivalent:""));menu.items.last?.target=self;let dock=NSMenuItem(title:"Graphite Dock",action:#selector(toggleDock),keyEquivalent:"");dock.target=self;dock.state=model.dockEnabled ? .on:.off;menu.addItem(dock);dockMenu=dock;menu.addItem(NSMenuItem(title:"Завершить",action:#selector(quit),keyEquivalent:"q"));menu.items.last?.target=self;item.menu=menu;status=item
        if model.dockEnabled {setDock(true)}else{p.orderFrontRegardless()}
    }
    func positionDock(){guard let dock=dockPanel,let visible=NSScreen.main?.visibleFrame else{return};dock.setFrame(DockFavorites.frame(in:visible),display:true)}
    func applicationDidChangeScreenParameters(_ notification:Notification){positionDock()}
    @objc func toggleDock(){model?.dockEnabled.toggle()}
    func setDock(_ enabled:Bool){
        dockMenu?.state=enabled ? .on:.off
        guard enabled,let model else{dockPanel?.orderOut(nil);return}
        if dockPanel==nil{
            let d=NSPanel(contentRect:NSRect(x:0,y:0,width:800,height:110),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
            d.isReleasedWhenClosed=false;d.isOpaque=false;d.backgroundColor = .clear;d.hasShadow=true;d.hidesOnDeactivate=false;d.level = .normal
            d.collectionBehavior=model.allSpaces ? [.canJoinAllSpaces,.ignoresCycle,.fullScreenNone]:[.ignoresCycle,.fullScreenNone]
            d.contentView=NSHostingView(rootView:GraphiteDockView(model:model));dockPanel=d
        }
        positionDock();dockPanel?.orderFrontRegardless();panel?.orderOut(nil)
    }
    func windowShouldClose(_ sender:NSWindow)->Bool {hidePanel();return false}
    func hidePanel(){panel?.orderOut(nil)}
    @objc func togglePanel(){if panel?.isVisible==true{hidePanel()}else{panel?.orderFrontRegardless()}}
    @objc func quit(){NSApp.terminate(nil)}
}
@main struct LauncherMain {
    static func arg(_ flag:String)->String? {let a=CommandLine.arguments;guard let i=a.firstIndex(of:flag),a.count>i+1 else{return nil};return a[i+1]}
    @MainActor static func main(){
        let fm=FileManager.default
        let root=arg("--root").map{URL(fileURLWithPath:$0,isDirectory:true)} ?? fm.homeDirectoryForCurrentUser.appendingPathComponent("Desktop/Macintosh Launchers",isDirectory:true)
        let manifest=arg("--manifest").map{URL(fileURLWithPath:$0)} ?? Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("LocalOnly/launchers.json")
        let icons=Bundle.main.resourceURL!.appendingPathComponent("Icons",isDirectory:true)
        if CommandLine.arguments.contains("--self-test"){do{try tests();print("SELF TEST PASS")}catch{fputs("SELF TEST FAIL\n",stderr);exit(1)};return}
        if CommandLine.arguments.contains("--audit-local"){do{let m=try LauncherResolver.loadManifest(at:manifest);let r=LauncherResolver(root:root);for entry in m.entries{_ = try r.resolve(entry);guard NSImage(contentsOf:icons.appendingPathComponent(entry.icon+".png")) != nil else{throw LauncherError.invalidEntry}};print("AUDIT PASS: \(m.entries.count) exact targets and icons, no launches")}catch{fputs("AUDIT FAIL: \(error.localizedDescription)\n",stderr);exit(1)};return}
        let app=NSApplication.shared;app.setActivationPolicy(.accessory)
        if let preview=arg("--render-dock-demo") {let synthetic=(try? LauncherResolver.loadManifest(at:manifest).entries) ?? [];let model=LauncherModel(entries:synthetic,root:root,icons:icons,demo:true);let renderer=ImageRenderer(content:GraphiteDockView(model:model).frame(width:800,height:110));renderer.scale=2;guard let image=renderer.nsImage,let t=image.tiffRepresentation,let rep=NSBitmapImageRep(data:t),let png=rep.representation(using:.png,properties:[:]) else{exit(1)};do{try png.write(to:URL(fileURLWithPath:preview),options:.withoutOverwriting);print("DOCK PREVIEW PASS")}catch{exit(1)};return}
        if let preview=arg("--render-demo") {let synthetic=(try? LauncherResolver.loadManifest(at:manifest).entries) ?? [];let model=LauncherModel(entries:synthetic,root:root,icons:icons,demo:true,message:"Предпросмотр • ничего не запускается");let renderer=ImageRenderer(content:LauncherView(model:model));renderer.scale=2;guard let image=renderer.nsImage,let t=image.tiffRepresentation,let rep=NSBitmapImageRep(data:t),let png=rep.representation(using:.png,properties:[:]) else{exit(1)};do{try png.write(to:URL(fileURLWithPath:preview),options:.withoutOverwriting);print("PREVIEW PASS")}catch{exit(1)};return}
        let delegate=AppDelegate(manifest:manifest,root:root,icons:icons);app.delegate=delegate;withExtendedLifetime(delegate){app.run()}
    }
    static func tests() throws {
        let fm=FileManager.default;let dir=fm.temporaryDirectory.appendingPathComponent("workspace-synthetic-\(UUID().uuidString)",isDirectory:true);try fm.createDirectory(at:dir,withIntermediateDirectories:false);defer{try? fm.removeItem(at:dir)}
        let root=dir.appendingPathComponent("Launchers",isDirectory:true);try fm.createDirectory(at:root,withIntermediateDirectories:false)
        let target=dir.appendingPathComponent("Example.app",isDirectory:true);try fm.createDirectory(at:target.appendingPathComponent("Contents"),withIntermediateDirectories:true)
        let info:[String:Any]=["CFBundleIdentifier":"local.example.synthetic","CFBundlePackageType":"APPL","CFBundleName":"Example"]
        try PropertyListSerialization.data(fromPropertyList:info,format:.xml,options:0).write(to:target.appendingPathComponent("Contents/Info.plist"))
        let alias=root.appendingPathComponent("Demo App");let b=try target.bookmarkData(options:[.suitableForBookmarkFile],includingResourceValuesForKeys:nil,relativeTo:nil);try URL.writeBookmarkData(b,to:alias)
        let real=try URL(resolvingAliasFileAt:alias,options:[.withoutUI,.withoutMounting]).resolvingSymlinksInPath().standardizedFileURL
        let a=LauncherEntry(id:"a",label:"Demo",category:.daily,kind:.appAlias,relativePath:"Demo App",icon:"generic-app",expectedBundleID:"local.example.synthetic",expectedTargetPath:real.path,expectedURL:nil)
        let w=LauncherEntry(id:"w",label:"Web",category:.wb,kind:.webLocation,relativePath:"Web.webloc",icon:"work",expectedBundleID:nil,expectedTargetPath:nil,expectedURL:"https://example.com/")
        try PropertyListSerialization.data(fromPropertyList:["URL":"https://example.com/"],format:.xml,options:0).write(to:root.appendingPathComponent("Web.webloc"))
        let m=LauncherManifest(version:1,entries:[a,w]);try LauncherResolver.validate(m);let resolver=LauncherResolver(root:root)
        let resolvedA=try resolver.resolve(a);let resolvedW=try resolver.resolve(w);guard resolvedA.path==real.path,resolvedW.absoluteString=="https://example.com/" else{throw LauncherError.wrongTarget}
        func rejected(_ test:()throws->Void)throws{do{try test()}catch{return};throw LauncherError.invalidEntry}
        try rejected{try LauncherResolver.validate(LauncherManifest(version:1,entries:[a,a]))}
        let traversal=LauncherEntry(id:"x",label:"Bad",category:.daily,kind:.appAlias,relativePath:"../Example.app",icon:"generic-app",expectedBundleID:"local.example.synthetic",expectedTargetPath:real.path,expectedURL:nil);try rejected{_ = try resolver.resolve(traversal)}
        let wrong=LauncherEntry(id:"a2",label:"Wrong",category:.daily,kind:.appAlias,relativePath:"Demo App",icon:"generic-app",expectedBundleID:"local.other",expectedTargetPath:real.path,expectedURL:nil);try rejected{_ = try resolver.resolve(wrong)}
        let unsafe=LauncherEntry(id:"u",label:"Bad",category:.wb,kind:.webLocation,relativePath:"Other.webloc",icon:"work",expectedBundleID:nil,expectedTargetPath:nil,expectedURL:"file:///etc/passwd");try rejected{try LauncherResolver.validate(LauncherManifest(version:1,entries:[unsafe]))}
        try PropertyListSerialization.data(fromPropertyList:["URL":"https://different.example/"],format:.xml,options:0).write(to:root.appendingPathComponent("Web.webloc"));try rejected{_ = try resolver.resolve(w)}
        let defaults=DockFavorites.defaults([a,w]);guard defaults.isEmpty,DockFavorites.validated(["w","a","a","unknown"],entries:[a,w])==["a"],DockFavorites.toggled("a",ids:[],entries:[a,w])==["a"],DockFavorites.toggled("a",ids:["a"],entries:[a,w]).isEmpty,DockFavorites.toggled("w",ids:[],entries:[a,w]).isEmpty else{throw LauncherError.invalidEntry}
        let f=NSRect(x:-100,y:75,width:800,height:450), d=DockFavorites.frame(in:f)
        guard f.contains(d),d.midX==f.midX,d.minY==f.minY+12, DockFavorites.frame(in:NSRect(x:0,y:0,width:400,height:300)).width==368 else{throw LauncherError.invalidEntry}
        print("Dock favorites validation, app-only selection, duplicate rejection and safe visible-frame geometry: OK")
        print("Synthetic alias + web resolver: OK; duplicate, traversal, wrong bundle, unsafe scheme, changed URL rejected; no apps opened")
    }
}
