import AppKit
import SwiftUI
import IOKit.ps
import UniformTypeIdentifiers
enum Palette:String,CaseIterable,Identifiable,Codable {case graphite="Графит",classic="Монохром",contrast="Контраст"
    var id:String{rawValue}
    var background:Color{switch self{case .graphite:return Color(white:0.10);case .classic:return Color(white:0.20);case .contrast:return .black}}
    var foreground:Color{self == .contrast ? .white:Color(red:0.89,green:0.90,blue:0.87)}
    var panel:Color{self == .contrast ? Color(white:0.10):Color(white:0.17)}
}
enum Page:String,CaseIterable,Identifiable,Codable {
    case appearance="Оформление",accessibility="Доступность",ecosystem="Экосистема",environment="Диагностика",privacy="Конфиденциальность",transfer="Перенос настроек"
    var id:String{rawValue}
    var icon:String{switch self{case .appearance:return "paintbrush";case .accessibility:return "accessibility";case .ecosystem:return "square.grid.2x2";case .environment:return "waveform.path.ecg";case .privacy:return "lock.shield";case .transfer:return "arrow.left.arrow.right"}}
    var keywords:String{switch self{case .appearance:return "цвет тема палитра фон контраст graphite";case .accessibility:return "текст шрифт анимация крупный движения accessibility";case .ecosystem:return "приложения island питомец companion часы clock виджеты widgets workspace рабочее пространство camera toolbox";case .environment:return "macos версия батарея заряд приложение статус";case .privacy:return "разрешения камера микрофон уведомления музыка доступ";case .transfer:return "импорт экспорт json сброс восстановление"}}
    func matches(_ q:String)->Bool {q.isEmpty || (rawValue+" "+keywords+" "+AppLanguage.en.text(rawValue)+" "+AppLanguage.en.text(keywords)).localizedCaseInsensitiveContains(q)}
}
struct OwnSettings:Codable,Equatable {
    let schemaVersion:Int
    var palette:Palette
    var large:Bool
    var reduce:Bool
    var compact:Bool
    var showBadges:Bool
    var startup:Page
    static let fresh=OwnSettings(schemaVersion:1,palette:.graphite,large:false,reduce:true,compact:false,showBadges:true,startup:.appearance)
    static func load(_ p:UserDefaults?)->OwnSettings {
        guard let p else{return .fresh}
        return OwnSettings(schemaVersion:1,palette:p.string(forKey:"ownPaletteV1").flatMap(Palette.init(rawValue:)) ?? .graphite,
        large:p.object(forKey:"ownLargeTypeV1") as? Bool ?? false,reduce:p.object(forKey:"ownReduceAnimationV1") as? Bool ?? true,
        compact:p.object(forKey:"ownCompactRowsV1") as? Bool ?? false,showBadges:p.object(forKey:"ownShowBadgesV1") as? Bool ?? true,
        startup:p.string(forKey:"ownStartupPageV1").flatMap(Page.init(rawValue:)) ?? .appearance)
    }
    func save(_ p:UserDefaults?){guard let p else{return};p.set(palette.rawValue,forKey:"ownPaletteV1");p.set(large,forKey:"ownLargeTypeV1");p.set(reduce,forKey:"ownReduceAnimationV1");p.set(compact,forKey:"ownCompactRowsV1");p.set(showBadges,forKey:"ownShowBadgesV1");p.set(startup.rawValue,forKey:"ownStartupPageV1")}
    static func decode(_ data:Data)throws->OwnSettings {
        guard data.count<=4096,let object=try JSONSerialization.jsonObject(with:data) as? [String:Any],
        Set(object.keys)==Set(["schemaVersion","palette","large","reduce","compact","showBadges","startup"]) else{throw CocoaError(.coderReadCorrupt)}
        let result=try JSONDecoder().decode(OwnSettings.self,from:data)
        guard result.schemaVersion==1 else{throw CocoaError(.coderReadCorrupt)}
        return result
    }
    func encode()throws->Data {try JSONEncoder().encode(self)}
}
enum Route:String,CaseIterable,Identifiable {
    case native,toolbox,camera,widgets,maintenance,care,island,companion,workspace,calendar,reminders,keyboard,photos,bro,communications
    var id:String{rawValue}
    var label:String {switch self{case .native:return "Системные настройки";case .toolbox:return "Toolbox";case .camera:return "Camera";case .widgets:return "Widgets";case .maintenance:return "Maintenance";case .care:return "System Care";case .island:return "Macintosh Island";case .companion:return "Happy Mac Companion";case .workspace:return "Workspace Panel";case .calendar:return "Calendar";case .reminders:return "Reminders";case .keyboard:return "Keyboard";case .photos:return "Photos";case .bro:return "Ассистент";case .communications:return "Communications"}}
    var icon:String {switch self{case .native:return "gearshape";case .toolbox:return "square.grid.2x2";case .camera:return "camera";case .widgets:return "rectangle.grid.1x2";case .maintenance:return "wrench";case .care:return "waveform.path.ecg";case .island:return "capsule";case .companion:return "desktopcomputer";case .workspace:return "folder";case .calendar:return "calendar";case .reminders:return "checklist";case .keyboard:return "keyboard";case .photos:return "photo";case .bro:return "bubble.left";case .communications:return "bubble.left.and.bubble.right"}}
    var bundle:String {switch self{case .native:return "com.apple.systempreferences";case .companion:return "local.happymac.companion.public";case .care:return "local.macintosh.systemcare.public";case .workspace:return "local.macintosh.workspace-panel";default:return "local.macintosh."+rawValue+".public"}}
    var guide:String {switch self{
        case .native:return "Штатные параметры macOS: в открывшемся окне."
        case .island:return "Раскройте Island: звук, ритм, события, часы, экран."
        case .companion:return "Нажмите питомца: сон, игры, таймер, видимость и локальные реакции."
        case .widgets:return "Меню Widgets: видимость и необязательные ретро-часы."
        case .workspace:return "Локальный запуск и организация рабочего пространства."
        case .camera:return "Фото, видео, микрофон — только по вашему выбору."
        case .maintenance,.care:return "Проверки и ручное обслуживание внутри приложения."
        default:return "Параметры и функции внутри своего приложения."
    }}
    func appURL()->URL? {
        if let app=NSRunningApplication.runningApplications(withBundleIdentifier:bundle).first(where:{!$0.isTerminated}),let url=app.bundleURL,Bundle(url:url)?.bundleIdentifier==bundle{return url}
        guard let url=NSWorkspace.shared.urlForApplication(withBundleIdentifier:bundle),Bundle(url:url)?.bundleIdentifier==bundle else{return nil}
        return url
    }
    func open()->Bool {
        if let app=NSRunningApplication.runningApplications(withBundleIdentifier:bundle).first(where:{!$0.isTerminated}){app.activate(options:[]);return true}
        guard let url=appURL() else{return false}
        NSWorkspace.shared.openApplication(at:url,configuration:NSWorkspace.OpenConfiguration(),completionHandler:nil);return true
    }
}
struct AppPresence:Equatable {let available:Bool;let version:String?}
struct SystemReading {
    let version:String,battery:Int?,charging:Bool?
    static func sample()->SystemReading {
        let v=ProcessInfo.processInfo.operatingSystemVersion
        var percent:Int?;var charging:Bool?
        if let info=IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),let list=IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]{
            for source in list {
                guard let d=IOPSGetPowerSourceDescription(info,source)?.takeUnretainedValue() as? [String:Any],d[kIOPSTypeKey] as? String==kIOPSInternalBatteryType,
                let cap=d[kIOPSCurrentCapacityKey] as? Int,let total=d[kIOPSMaxCapacityKey] as? Int,total>0 else{continue}
                percent=min(100,max(0,Int(Double(cap)*100/Double(total))));charging=d[kIOPSIsChargingKey] as? Bool;break
            }
        }
        return SystemReading(version:"\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)",battery:percent,charging:charging)
    }
}
final class SettingsModel:ObservableObject{
    let prefs:UserDefaults?
    @Published var settings:OwnSettings {didSet{settings.save(prefs)}}
    @Published var language:AppLanguage {didSet{prefs?.set(language.rawValue,forKey:"ownLanguageV1")}}
    @Published var page:Page
    @Published var search=""
    @Published var reading:SystemReading
    @Published var presence:[Route:AppPresence]=[:]
    @Published var message="Настройки только этого приложения."
    @Published var messageRoute:Route?
    var localizedMessage:String{language.text(message)+(messageRoute.map{language.text($0.label)} ?? "")}
    func post(_ value:String,route:Route?=nil){message=value;messageRoute=route}
    @Published var pending:OwnSettings?
    @Published var confirmImport=false
    @Published var confirmReset=false
    init(prefs:UserDefaults? = .standard,synthetic:Bool=false){
        self.prefs=prefs;let s=OwnSettings.load(prefs);settings=s;page=s.startup;language=AppLanguage(rawValue:prefs?.string(forKey:"ownLanguageV1") ?? "") ?? .system
        reading=synthetic ? SystemReading(version:"27.3.1",battery:75,charging:true):SystemReading.sample()
        if synthetic{presence=[.native:AppPresence(available:true,version:nil),.island:AppPresence(available:true,version:"TEST")]}
        else{refresh()}
    }
    var query:String{search.trimmingCharacters(in:.whitespacesAndNewlines)}
    var pages:[Page]{Page.allCases.filter{$0.matches(query)}}
    var routes:[Route]{Route.allCases.filter{query.isEmpty || ($0.label+" "+$0.guide+" "+AppLanguage.en.text($0.label)+" "+AppLanguage.en.text($0.guide)).localizedCaseInsensitiveContains(query)}}
    func refresh(){
        reading=SystemReading.sample()
        presence=Dictionary(uniqueKeysWithValues:Route.allCases.map{route in let url=route.appURL();return (route,AppPresence(available:url != nil,version:url.flatMap{Bundle(url:$0)?.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String}))})
        post("Обновлены локальные показатели.")
    }
    func open(_ route:Route){if route.open(){post("Открывается ",route:route)}else{post("Приложение не зарегистрировано.")}}
    func apply(_ value:OwnSettings){settings=value;pending=nil;confirmImport=false;post("Настройки этого окна применены.")}
    func reset(){settings = .fresh;language = .system;page = .appearance;confirmReset=false;post("Сброшены только параметры Settings.")}
    func export(){
        let panel=NSSavePanel();panel.title=language.text("Экспорт JSON");panel.allowedContentTypes=[.json];panel.nameFieldStringValue="Macintosh-Settings.json"
        guard panel.runModal() == .OK,let url=panel.url else{return}
        do{try settings.encode().write(to:url,options:.atomic);post("Экспортированы только параметры Settings.")}catch{post("Не удалось сохранить файл.")}
    }
    func importSettings(){
        let panel=NSOpenPanel();panel.title=language.text("Импорт JSON");panel.canChooseFiles=true;panel.canChooseDirectories=false;panel.allowsMultipleSelection=false;panel.allowedContentTypes=[.json]
        guard panel.runModal() == .OK,let url=panel.url else{return}
        let scoped=url.startAccessingSecurityScopedResource();defer{if scoped{url.stopAccessingSecurityScopedResource()}}
        do{
            let info=try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey,.fileSizeKey])
            guard info.isRegularFile==true,info.isSymbolicLink != true,let size=info.fileSize,size>=0,size<=4096 else{throw CocoaError(.coderReadCorrupt)}
            let file=try FileHandle(forReadingFrom:url);defer{try? file.close()}
            pending=try OwnSettings.decode(file.read(upToCount:4097) ?? Data());confirmImport=true
        }catch{pending=nil;post("Неверный формат JSON v1 или файл больше 4 КиБ.")}
    }
}
struct SettingsView:View {
    @ObservedObject var model:SettingsModel
    var previewImportOnly=false
    var gap:CGFloat{model.settings.compact ? 8:14}
    func t(_ value:String)->String{model.language.text(value)}
    @ViewBuilder var body:some View {
        if previewImportOnly {importPanel}else{
        VStack(spacing:0){
            HStack{Image(systemName:"gearshape.fill").font(.title2);Text("MACINTOSH SETTINGS").font(.system(.headline,design:.monospaced));Spacer();TextField(t("Поиск настроек"),text:$model.search).accessibilityLabel(t("Поиск настроек")).textFieldStyle(.roundedBorder).frame(maxWidth:240)}
                .padding(16)
            Divider()
            HStack(alignment:.top,spacing:0){
                VStack(alignment:.leading,spacing:5){
                    ForEach(model.pages){page in Button{model.page=page;model.search=""}label:{HStack{Image(systemName:page.icon).frame(width:22);Text(t(page.rawValue));Spacer()}.padding(9).background(model.page==page && model.query.isEmpty ? Color.white.opacity(0.13):Color.clear)}.buttonStyle(.plain).accessibilityLabel(t(page.rawValue))}
                    Spacer()
                    Text(t("Только свои настройки")).font(.caption2).foregroundStyle(.secondary)
                }.frame(width:220).padding(10).background(model.settings.palette.panel)
                Divider()
                ScrollView{
                    VStack(alignment:.leading,spacing:gap){
                        if !model.query.isEmpty{
                            Text(t("РЕЗУЛЬТАТЫ ПОИСКА")).font(.system(.headline,design:.monospaced))
                            ForEach(model.pages){page in Button(t(page.rawValue)){model.page=page;model.search=""}}
                            ForEach(model.routes){route in routeRow(route)}
                            if model.pages.isEmpty && model.routes.isEmpty{Text(t("Совпадений нет"))}
                        }else{content(model.page)}
                    }.frame(maxWidth:.infinity,alignment:.leading).padding(18)
                }
            }
            Divider();Text(model.localizedMessage).font(.caption).frame(maxWidth:.infinity,alignment:.leading).padding(12)
        }.font(.system(size:model.settings.large ? 17:13,design:.monospaced)).foregroundStyle(model.settings.palette.foreground).background(model.settings.palette.background)
        .animation(model.settings.reduce ? nil:.easeInOut(duration:0.2),value:model.settings.palette).preferredColorScheme(.dark).frame(minWidth:720,minHeight:520)
        .onChange(of:model.language){value in NSApp.mainMenu?.items.first?.submenu?.items.first?.title=value.text("Завершить Macintosh Settings")}
        .confirmationDialog(t("Сбросить только оформление и параметры Macintosh Settings?"),isPresented:$model.confirmReset){Button(t("Сбросить"),role:.destructive){model.reset()};Button(t("Отмена"),role:.cancel){}}
        .sheet(isPresented:$model.confirmImport,onDismiss:{model.pending=nil}){importPanel}
        }
    }
    var importPanel:some View {
            VStack(alignment:.leading,spacing:12){
                Text(t("ПРЕДПРОСМОТР НАСТРОЕК")).font(.system(.headline,design:.monospaced))
                if let p=model.pending{
                    Text(t("Палитра: ")+t(p.palette.rawValue))
                    Text(t("Крупный текст: ")+(p.large ? t("да"):t("нет"))+t(" · Без анимации: ")+(p.reduce ? t("да"):t("нет")))
                    Text(t("Компактные строки: ")+(p.compact ? t("да"):t("нет"))+t(" · Статусы: ")+(p.showBadges ? t("да"):t("нет")))
                    Text(t("Начальный раздел: ")+t(p.startup.rawValue))
                    Text(t("Будут заменены только параметры Macintosh Settings; другие приложения и данные не изменятся.")).font(.caption)
                    HStack{Button(t("Применить")){model.apply(p)};Button(t("Отмена")){model.confirmImport=false}}
                }
            }.padding(20).frame(width:440).background(model.settings.palette.background)
    }
    @ViewBuilder func content(_ page:Page)->some View {
        Text(t(page.rawValue)).font(.system(.title2,design:.monospaced)).bold()
        switch page {
        case .appearance:
            Picker(t("Язык приложения"),selection:$model.language){ForEach(AppLanguage.allCases){choice in Text(choice.title(in:model.language)).tag(choice)}}
            Picker(t("Палитра"),selection:$model.settings.palette){ForEach(Palette.allCases){Text(t($0.rawValue)).tag($0)}}.pickerStyle(.segmented)
            Toggle(t("Компактные строки"),isOn:$model.settings.compact)
            Toggle(t("Показывать наличие и версии приложений"),isOn:$model.settings.showBadges)
            Picker(t("Раздел при запуске"),selection:$model.settings.startup){ForEach(Page.allCases){Text(t($0.rawValue)).tag($0)}}
            Text(t("Оформление применяется здесь сразу, не переписывает настройки других приложений.")).font(.caption)
        case .accessibility:
            Toggle(t("Крупный текст"),isOn:$model.settings.large)
            Toggle(t("Без анимации"),isOn:$model.settings.reduce)
            Button(t("Высокий контраст")){model.settings.palette = .contrast}
            Text(t("Настройки только этого окна. Системные параметры доступны через штатное приложение.")).font(.caption)
            routeRow(.native)
        case .ecosystem:
            Text(t("Открывайте нужный модуль. Его собственные настройки изменяются в нём.")).font(.caption)
            ForEach(Route.allCases.filter{$0 != .native}){routeRow($0)}
            routeRow(.native)
        case .environment:
            HStack{metric("macOS",model.reading.version);metric(t("Аккумулятор"),model.reading.battery.map{"\($0)%"} ?? t("Недоступно"));metric(t("Зарядка"),model.reading.charging.map{$0 ? t("Да"):t("Нет")} ?? "—")}
            Button(t("Обновить показатели")){model.refresh()}
            ForEach(Route.allCases.filter{$0 != .native}){routeRow($0)}
        case .privacy:
            Text(t("Settings не запрашивает доступ к камере, микрофону, геопозиции, уведомлениям или перепискам.")).font(.system(size:12))
            Text(t("Статус доступа других приложений не проверяется. Не считаем его предоставленным или запрещённым. Разрешения изменяет пользователь в macOS.")).font(.caption)
            routeRow(.native)
            Text(t("Camera: фото/видео и микрофон по выбору. Island: звук и Music только после согласия. Companion: Focus/Музыка по отдельному выбору. Calendar/Reminders: штатный доступ. Откройте нужный модуль, чтобы увидеть его собственную настройку.")).font(.caption)
            ForEach([Route.camera,.island,.companion,.calendar,.reminders]){routeRow($0)}
        case .transfer:
            Text(t("JSON v1 содержит только палитру, размер текста, анимацию, плотность строк, статусы и начальный раздел. Никаких заметок, фотографий или аккаунтов.")).font(.caption)
            Text(t("Язык хранится отдельно от JSON v1.")).font(.caption2)
            HStack{Button(t("Экспорт JSON")){model.export()};Button(t("Импорт JSON")){model.importSettings()}}
            Button(t("Сбросить мои настройки")){model.confirmReset=true}
        }
    }
    func metric(_ key:String,_ value:String)->some View {VStack(alignment:.leading){Text(key).font(.caption);Text(value).font(.system(size:18,weight:.semibold,design:.monospaced))}.frame(maxWidth:.infinity,alignment:.leading).padding(10).background(model.settings.palette.panel)}
    func routeRow(_ route:Route)->some View {
        VStack(alignment:.leading,spacing:4){
            HStack{Image(systemName:route.icon).frame(width:22);Text(t(route.label)).bold();Spacer()
                if model.settings.showBadges{Text(model.presence[route]?.available==true ? (model.presence[route]?.version ?? t("Есть")):t("Не найдено")).font(.caption2)}
                Button{model.open(route)}label:{Text(t("Открыть")).frame(minHeight:AppLanguage.minimumControlHeight)}.accessibilityLabel(t("Открыть")+" "+t(route.label)).disabled(model.presence[route]?.available != true)
            };Text(t(route.guide)).font(.caption)
        }.padding(model.settings.compact ? 6:10).background(model.settings.palette.panel)
    }
}
final class Delegate:NSObject,NSApplicationDelegate{
    var window:NSWindow?
    func applicationDidFinishLaunching(_ note:Notification){
        let w=NSWindow(contentRect:NSRect(x:0,y:0,width:820,height:620),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        w.title="Macintosh Settings";w.contentView=NSHostingView(rootView:SettingsView(model:SettingsModel()));w.center();w.orderFront(nil);window=w
        let menu=NSMenu();let item=NSMenuItem();menu.addItem(item);let sub=NSMenu();sub.addItem(withTitle:(AppLanguage(rawValue:UserDefaults.standard.string(forKey:"ownLanguageV1") ?? "") ?? .system).text("Завершить Macintosh Settings"),action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q");item.submenu=sub;NSApp.mainMenu=menu
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{true}
}
if CommandLine.arguments.contains("--diagnostic-test"){
    let facts=SystemReading.sample()
    guard !facts.version.isEmpty,facts.battery.map({(0...100).contains($0)}) ?? true,Route.native.appURL() != nil else{exit(1)}
    let model=SettingsModel(prefs:nil)
    guard model.presence[.native]?.available==true,model.presence.count==Route.allCases.count else{exit(1)}
    print("PASS: live read-only macOS/battery range and exact registered/running known-app metadata; no paths, accounts, permission queries or app launches.")
    exit(0)
}
if CommandLine.arguments.contains("--self-test"){
    guard let bytes=try? OwnSettings.fresh.encode(),(try? OwnSettings.decode(bytes)) == .fresh,
          (try? OwnSettings.decode(Data("{\"schemaVersion\":2}".utf8)))==nil,
          Route.native.bundle=="com.apple.systempreferences",Route.companion.bundle=="local.happymac.companion.public",Route.workspace.bundle=="local.macintosh.workspace-panel",
          Set(Route.allCases.map(\.bundle)).count==Route.allCases.count,Page.ecosystem.matches("питомец"),!Page.appearance.matches("медицина") else{exit(1)}
    _=NSApplication.shared;NSApp.setActivationPolicy(.prohibited)
    let suiteName="local.macintosh.settings.preview."+UUID().uuidString;guard let suite=UserDefaults(suiteName:suiteName) else{exit(1)}
    let model=SettingsModel(prefs:suite,synthetic:true)
    model.settings.large=true;model.settings.palette = .contrast;model.settings.startup = .privacy
    guard OwnSettings.load(suite)==model.settings else{exit(1)}
    model.reset();guard OwnSettings.load(suite)==OwnSettings.fresh else{exit(1)}
    guard AppLanguage.resolved(.system,preferred:"pl-PL") == .en,AppLanguage.resolved(.system,preferred:"ru-RU") == .ru,
          AppLanguage.contrast(0.88,0.20)>4.5,AppLanguage.minimumControlHeight>=30,AppLanguage.english.count==84,
          Page.environment.matches("battery"),Page.ecosystem.matches("pet") else{exit(1)}
    for language in [AppLanguage.ru,.en] {
      model.language=language;model.settings.large=true;model.settings.palette = .contrast
      guard suite.string(forKey:"ownLanguageV1")==language.rawValue else{exit(1)}
      for page in Page.allCases {
        model.page=page
        let host=NSHostingController(rootView:SettingsView(model:model));host.sizingOptions=[]
        let panel=NSWindow(contentRect:NSRect(x:0,y:0,width:820,height:620),styleMask:[.borderless],backing:.buffered,defer:false);panel.isReleasedWhenClosed=false;panel.contentViewController=host;panel.setContentSize(NSSize(width:820,height:620));host.view.layoutSubtreeIfNeeded()
        guard let rep=host.view.bitmapImageRepForCachingDisplay(in:host.view.bounds),!panel.isVisible else{exit(1)}
        host.view.cacheDisplay(in:host.view.bounds,to:rep)
        if CommandLine.arguments.contains("--preview-artifacts"),page == .appearance || page == .privacy{
            guard let data=rep.representation(using:.png,properties:[:]) else{exit(1)}
            try? data.write(to:URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("Synthetic-Settings-"+language.rawValue+"-"+(page == .appearance ? "appearance":"privacy")+".png"),options:.atomic)
        }
        panel.close()
      }
      model.pending = .fresh
      let importHost=NSHostingController(rootView:SettingsView(model:model,previewImportOnly:true));importHost.sizingOptions=[]
      let importWindow=NSWindow(contentRect:NSRect(x:0,y:0,width:470,height:320),styleMask:[.borderless],backing:.buffered,defer:false);importWindow.isReleasedWhenClosed=false;importWindow.contentViewController=importHost;importWindow.setContentSize(NSSize(width:470,height:320));importHost.view.layoutSubtreeIfNeeded()
      guard let importRep=importHost.view.bitmapImageRepForCachingDisplay(in:importHost.view.bounds),!importWindow.isVisible else{exit(1)}
      importHost.view.cacheDisplay(in:importHost.view.bounds,to:importRep);importWindow.close();model.pending=nil
    }
    suite.removePersistentDomain(forName:suiteName)
    print("PASS: RU/EN complete own UI with English fallback, bilingual search, contrast/control-size and 12 hidden section and two import preview renders, schema 1 own prefs, exact keys/version rejection, persisted/reset own-only, section search, fixed routes, six hidden sections synthetic status, no external actions.")
    exit(0)
}
let app=NSApplication.shared;let delegate=Delegate();app.delegate=delegate;app.setActivationPolicy(.regular);app.run()
