import AppKit
import SwiftUI
import CryptoKit
import Foundation

struct SystemFacts {
    let version:String
    let uptime:TimeInterval
    let free:Int64?
    static func sample() -> SystemFacts {
        let version = ProcessInfo.processInfo.operatingSystemVersion
        let capacity = try? URL(fileURLWithPath:"/").resourceValues(forKeys:[.volumeAvailableCapacityForImportantUsageKey])
        return SystemFacts(version:"\(version.majorVersion).\(version.minorVersion).\(version.patchVersion)",uptime:ProcessInfo.processInfo.systemUptime,free:capacity?.volumeAvailableCapacityForImportantUsage)
    }
    static func duration(_ value:TimeInterval) -> String {
        guard value.isFinite,value>=0,value<Double(Int.max) else{return "—"}
        let minutes=Int(value)/60
        return "\(minutes/1440) д · \(minutes/60%24) ч · \(minutes%60) мин"
    }
    var freeText:String {free.map{ByteCountFormatter.string(fromByteCount:$0,countStyle:.file)} ?? "Недоступно"}
}
enum FileDigest {
    static func hex<D:Digest>(_ digest:D)->String { digest.map{String(format:"%02x",$0)}.joined() }
    static func hash(_ url:URL) throws -> String {
        let info=try url.resourceValues(forKeys:[.isRegularFileKey,.isSymbolicLinkKey])
        guard info.isRegularFile==true,info.isSymbolicLink != true else {throw CocoaError(.fileReadUnsupportedScheme)}
        let file=try FileHandle(forReadingFrom:url);defer{try? file.close()}
        var hash=SHA256()
        while let data=try file.read(upToCount:1_048_576),!data.isEmpty {hash.update(data:data)}
        return hex(hash.finalize())
    }
    static func normalize(_ value:String)->String? {
        let candidate=value.trimmingCharacters(in:.whitespacesAndNewlines).lowercased()
        return candidate.count==64 && candidate.allSatisfy{"0123456789abcdef".contains($0)} ? candidate : nil
    }
}
enum Tool:CaseIterable {
    case disk,monitor,updates,backup,desktop,security,storage
    var title:String {
        switch self {
        case .disk:return "Дисковая утилита"
        case .monitor:return "Мониторинг системы"
        case .updates:return "Обновление ПО"
        case .backup:return "Резервная копия"
        case .desktop:return "Finder / Dock"
        case .security:return "Защита"
        case .storage:return "Хранилище"
        }
    }
    var shortTitle:String {
        switch self {
        case .disk:return "Диск"
        case .monitor:return "Нагрузка"
        case .updates:return "Обновления"
        case .backup:return "Копия"
        case .desktop:return "Finder / Dock"
        case .security:return "Защита"
        case .storage:return "Хранилище"
        }
    }
    var symbol:String {
        switch self {
        case .disk:return "internaldrive"
        case .monitor:return "waveform.path.ecg"
        case .updates:return "arrow.triangle.2.circlepath"
        case .backup:return "clock.arrow.circlepath"
        case .desktop:return "macwindow"
        case .security:return "lock.shield"
        case .storage:return "externaldrive"
        }
    }
    var guide:String {
        switch self {
        case .disk:return "Диск → Первая помощь. Сначала резервная копия. Проверка может исправлять ошибки; приложение её не запускает."
        case .monitor:return "Посмотрите нагрузку CPU, память и энергию. Не завершайте незнакомые процессы."
        case .updates:return "Настройки → Основные → Обновление ПО. Установка только вручную."
        case .backup:return "Настройки → Основные → Time Machine. Проверьте дату последней успешной копии."
        case .desktop:return "Настройки → Рабочий стол и Dock. Измените только нужные параметры."
        case .security:return "Настройки → Сеть → Брандмауэр; Конфиденциальность и безопасность → FileVault."
        case .storage:return "Настройки → Основные → Хранилище. Просмотрите категории, ничего не удаляйте автоматически."
        }
    }
    var bundle:String {
        switch self {
        case .disk:return "com.apple.DiskUtility"
        case .monitor:return "com.apple.ActivityMonitor"
        default:return "com.apple.systempreferences"
        }
    }
}
struct FolderSummary {
    var count=0, directories=0, skipped=0, errors=0
    var bytes:Int64=0
    var partial=false
    var text:String {
        "\(count) файлов · \(directories) папок · "+ByteCountFormatter.string(fromByteCount:bytes,countStyle:.file)+(partial ? " · неполный результат":"")+(skipped+errors>0 ? " · пропущено/ошибок: \(skipped+errors)":"")
    }
}
enum DirectoryAudit {
    static let keys:Set<URLResourceKey>=[.isDirectoryKey,.isRegularFileKey,.isSymbolicLinkKey,.isPackageKey,.fileSizeKey]
    static func summarize(_ root:URL,maxItems:Int=100_000,maxSeconds:TimeInterval=10)->FolderSummary? {
        guard root.isFileURL, let facts=try? root.resourceValues(forKeys:keys),facts.isDirectory==true,facts.isSymbolicLink != true else{return nil}
        var summary=FolderSummary()
        let deadline=ProcessInfo.processInfo.systemUptime+maxSeconds
        var visited=0
        guard let enumerator=FileManager.default.enumerator(at:root,includingPropertiesForKeys:Array(keys),options:[.skipsHiddenFiles,.skipsPackageDescendants],errorHandler:{_,_ in summary.errors+=1;return true}) else{return nil}
        while let url=enumerator.nextObject() as? URL {
            if visited>=maxItems || ProcessInfo.processInfo.systemUptime>=deadline {summary.partial=true;break}
            visited+=1
            guard let v=try? url.resourceValues(forKeys:keys) else{summary.errors+=1;enumerator.skipDescendants();continue}
            if v.isSymbolicLink==true || v.isPackage==true {summary.skipped+=1;enumerator.skipDescendants();continue}
            if v.isDirectory==true {summary.directories+=1}
            else if v.isRegularFile==true,let size=v.fileSize,size>=0 {
                summary.count+=1
                let (total,overflow)=summary.bytes.addingReportingOverflow(Int64(size))
                if overflow {summary.partial=true;break}
                summary.bytes=total
            } else {summary.skipped+=1}
        }
        return summary
    }
    static func validBundleID(_ id:String)->Bool {
        guard id.utf8.count<=160,id==id.trimmingCharacters(in:.whitespacesAndNewlines), !id.lowercased().hasPrefix("com.apple.") else{return false}
        let parts=id.split(separator:".",omittingEmptySubsequences:false)
        return parts.count>=3 && parts.allSatisfy{!$0.isEmpty && $0.first?.isLetter==true && $0.utf8.allSatisfy{(65...90).contains($0)||(97...122).contains($0)||(48...57).contains($0)||$0==45}}
    }
    static func metadataInventory(_ folder:URL)->[String]? {
        guard let root=try? folder.resourceValues(forKeys:keys),root.isDirectory==true,root.isSymbolicLink != true else{return nil}
        guard let listed=try? FileManager.default.contentsOfDirectory(at:folder,includingPropertiesForKeys:Array(keys),options:[.skipsHiddenFiles]) else{return nil}
        return listed.prefix(5000).compactMap{url in
            guard url.pathExtension.lowercased()=="app",let v=try? url.resourceValues(forKeys:keys),v.isDirectory==true,v.isSymbolicLink != true,let id=Bundle(url:url)?.bundleIdentifier else{return nil}
            return url.deletingPathExtension().lastPathComponent+" · "+id
        }.sorted()
    }
    static func exactCandidate(_ folder:URL,id:String)->Bool {
        guard validBundleID(id),folder.lastPathComponent==id,let v=try? folder.resourceValues(forKeys:keys),v.isDirectory==true,v.isSymbolicLink != true else{return false}
        return true
    }
}
final class Maintenance:ObservableObject {
    @Published var facts=SystemFacts.sample()
    @Published var message="Ничего не изменено."
    @Published var digest=""
    @Published var expected=""
    @Published var hashing=false
    @Published var guide:Tool?=nil
    @Published var auditBusy=false
    @Published var auditText=""
    @Published var inventory:[String]=[]
    @Published var candidateID=""
    @Published var candidateText=""
    func chooseFolder(_ title:String)->URL? {
        let picker=NSOpenPanel()
        picker.title=title;picker.message="Только выбранная папка. Файлы не изменяются."
        picker.canChooseFiles=false;picker.canChooseDirectories=true;picker.allowsMultipleSelection=false
        return picker.runModal() == .OK ? picker.url:nil
    }
    func summarizeFolder() {
        guard !auditBusy,let folder=chooseFolder("Выберите папку для оценки размера") else{return}
        auditBusy=true;auditText="Оценка…"
        DispatchQueue.global(qos:.utility).async {
            let result=DirectoryAudit.summarize(folder)
            DispatchQueue.main.async{self.auditBusy=false;self.auditText=result?.text ?? "Папка недоступна или является ссылкой."}
        }
    }
    func listApps() {
        guard !auditBusy,let folder=chooseFolder("Выберите папку с приложениями") else{return}
        auditBusy=true;inventory=[];auditText="Чтение метаданных…"
        DispatchQueue.global(qos:.utility).async {
            let result=DirectoryAudit.metadataInventory(folder)
            DispatchQueue.main.async{self.auditBusy=false;self.inventory=result ?? [];self.auditText=result.map{"Найдено пакетов: \($0.count) (до первых 5000 элементов)"} ?? "Папка недоступна."}
        }
    }
    func checkCandidate() {
        let id=candidateID
        guard DirectoryAudit.validBundleID(id) else{candidateText="Введите точный сторонний bundle ID (например org.example.app), не Apple.";return}
        guard let folder=chooseFolder("Выберите предполагаемую папку с точным bundle ID") else{return}
        guard DirectoryAudit.exactCandidate(folder,id:id) else{candidateText="Имя папки не совпадает с ID, папка недоступна или является ссылкой.";return}
        if NSWorkspace.shared.urlForApplication(withBundleIdentifier:id) != nil {candidateText="Приложение зарегистрировано в системе. Не считать остатком.";return}
        candidateText="Система не нашла зарегистрированное приложение с этим ID. Это только кандидат на ручную проверку, не доказательство ненужности. Ничего не удаляется."
    }

    func refresh(){facts=SystemFacts.sample();message="Обновлены только системные показатели."}
    func open(_ tool:Tool){
        guide=tool
        guard let app=NSWorkspace.shared.urlForApplication(withBundleIdentifier:tool.bundle) else {message="Системная программа недоступна.";return}
        NSWorkspace.shared.openApplication(at:app,configuration:NSWorkspace.OpenConfiguration()) {_,error in
            DispatchQueue.main.async{self.message=error==nil ? "Открыта системная программа. \(tool.guide)" : "Не удалось открыть системную программу."}
        }
    }
    func selectFile(){
        guard !hashing else{return}
        let panel=NSOpenPanel()
        panel.title="Выберите один локальный файл для SHA-256"
        panel.message="Файл прочтётся только для вычисления суммы. Его содержимое и имя не сохраняются."
        panel.canChooseFiles=true;panel.canChooseDirectories=false;panel.allowsMultipleSelection=false
        guard panel.runModal() == .OK,let url=panel.url,url.isFileURL else{return}
        hashing=true;digest="";expected="";message="Вычисляется SHA-256 выбранного файла."
        DispatchQueue.global(qos:.userInitiated).async {
            let hash=try? FileDigest.hash(url)
            DispatchQueue.main.async {
                self.hashing=false
                self.digest=hash ?? ""
                self.message=hash==nil ? "Не удалось прочитать выбранный обычный файл." : "SHA-256 готова. Файл не изменён."
            }
        }
    }
}
private let graphite=Color(white:0.10)
private let panelColor=Color(white:0.16)
private let ash=Color(white:0.69)
private let silver=Color(white:0.91)
struct PixelMac:View {
    var body:some View {
        Canvas { context,size in
            let rows=["11111111111","10000000001","10111111101","10100000101","10101010101","10100100101","10101110101","10100000101","10111111101","10000000001","10000001101","11111111111","00111111100","00100000100"]
            let cell=min(size.width/11,size.height/14)
            let x=(size.width-11*cell)/2,y=(size.height-14*cell)/2
            for (r,row) in rows.enumerated(){for (c,v) in row.enumerated() where v=="1" {context.fill(Path(CGRect(x:x+CGFloat(c)*cell,y:y+CGFloat(r)*cell,width:cell,height:cell)),with:.color(silver))}}
        }
    }
}
struct MaintenanceButtonStyle:ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration:Configuration)->some View {
        MaintenanceButtonBody(configuration:configuration,reduceMotion:reduceMotion)
    }
}
private struct MaintenanceButtonBody:View{
    let configuration:ButtonStyle.Configuration
    let reduceMotion:Bool
    @Environment(\.isEnabled) private var enabled
    @State private var hovering=false
    var body:some View{
        configuration.label
            .font(.system(size:12,weight:.semibold,design:.monospaced))
            .padding(.horizontal,10).padding(.vertical,8)
            .frame(minHeight:33)
            .foregroundStyle(silver.opacity(enabled ? 1:0.42))
            .background(Color(white:configuration.isPressed ? 0.31:hovering ? 0.26:0.20),in:RoundedRectangle(cornerRadius:5))
            .overlay(RoundedRectangle(cornerRadius:5).stroke(ash.opacity(enabled ? 0.44:0.18),lineWidth:1))
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985:1)
            .animation(reduceMotion ? nil:.easeOut(duration:0.14),value:configuration.isPressed)
            .animation(reduceMotion ? nil:.easeOut(duration:0.14),value:hovering)
            .onHover{hovering=$0}
    }
}
struct Card<C:View>:View {
    let title:String
    @ViewBuilder let content:C
    var body:some View {
        VStack(alignment:.leading,spacing:0){
            HStack(spacing:6){
                Rectangle().stroke(silver,lineWidth:1).frame(width:9,height:9)
                Text(title.uppercased()).font(.system(size:11,weight:.bold,design:.monospaced)).foregroundStyle(silver)
                Spacer()
                VStack(spacing:2){ForEach(0..<3){_ in Rectangle().fill(ash).frame(height:1)}}.frame(width:28)
            }.padding(8).background(Color(white:0.22))
            Rectangle().fill(ash.opacity(0.55)).frame(height:1)
            VStack(alignment:.leading,spacing:9){content}.padding(13).frame(maxWidth:.infinity,alignment:.leading)
        }.background(Rectangle().fill(panelColor).shadow(color:.black.opacity(0.55),radius:0,x:2,y:2))
            .overlay(Rectangle().stroke(ash.opacity(0.45),lineWidth:1))
    }
}
struct MaintenanceView:View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showPlan=false
    @ObservedObject var model:Maintenance
    var body:some View {
        VStack(spacing:0){
            HStack(spacing:13){
                PixelMac().frame(width:42,height:52)
                VStack(alignment:.leading,spacing:4){
                    Text("MACINTOSH").font(.system(size:11,weight:.bold,design:.monospaced)).tracking(1).foregroundStyle(ash)
                    Text("Maintenance").font(.system(size:26,weight:.semibold,design:.monospaced))
                }
                Spacer()
                Button{model.refresh()}label:{Image(systemName:"arrow.clockwise").font(.system(size:15,weight:.semibold))}.buttonStyle(MaintenanceButtonStyle()).accessibilityLabel("Обновить показатели").help("Обновить показатели")
            }.padding(20)
            ScrollView {
                VStack(spacing:12){
                    Card(title:"01 / Система"){
                        HStack(alignment:.top,spacing:20){
                            metric("macOS",model.facts.version)
                            metric("Время работы",SystemFacts.duration(model.facts.uptime))
                            metric("Доступно на томе",model.facts.freeText)
                        }
                        Text("Оценка ёмкости, не объём для удаления.").font(.caption).foregroundStyle(ash)
                    }
                    Card(title:"02 / Инструменты"){
                        LazyVGrid(columns:[GridItem(.adaptive(minimum:185),spacing:8)],alignment:.leading,spacing:8){
                            ForEach(Tool.allCases,id:\.self){tool in
                                Button{model.open(tool)}label:{
                                    HStack{Image(systemName:tool.symbol).frame(width:19);Text(tool.shortTitle);Spacer();Image(systemName:"arrow.up.right").font(.caption)}
                                        .font(.system(size:11,weight:.semibold,design:.monospaced)).padding(8).frame(maxWidth:.infinity,alignment:.leading)
                                }.buttonStyle(MaintenanceButtonStyle()).accessibilityLabel(tool.title).help(tool.guide)
                            }
                        }
                        Text(model.guide?.guide ?? "Выберите инструмент.").font(.system(size:11)).foregroundStyle(ash).fixedSize(horizontal:false,vertical:true).contentTransition(reduceMotion ? .identity:.opacity).animation(reduceMotion ? nil:.easeInOut(duration:0.2),value:model.guide)
                        Divider()
                        Text("Брандмауэр • FileVault • Time Machine").font(.system(size:11,weight:.semibold,design:.monospaced))
                        Text("Проверьте статус в Настройках. Права администратора не нужны.").font(.caption).foregroundStyle(ash).fixedSize(horizontal:false,vertical:true)
                    }
                    Card(title:"03 / SHA-256"){
                        Button{model.selectFile()}label:{Label(model.hashing ? "Вычисление…" : "Выбрать один файл",systemImage:"doc.badge.plus")}.buttonStyle(MaintenanceButtonStyle()).disabled(model.hashing)
                        if model.hashing {if reduceMotion{Text("Вычисление…").font(.caption).foregroundStyle(ash)}else{ProgressView().controlSize(.small)}}
                        if !model.digest.isEmpty {
                            Text(model.digest).font(.system(size:12,design:.monospaced)).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                            TextField("Ожидаемая SHA-256 (необязательно)",text:$model.expected)
                            if !model.expected.isEmpty {Text(FileDigest.normalize(model.expected).map{$0==model.digest ? "Совпадает" : "Не совпадает"} ?? "Введите 64 шестнадцатеричных символа").font(.caption).foregroundStyle(ash)}
                        }
                        Text("Локальная целостность, не подлинность файла.").font(.caption).foregroundStyle(ash)
                    }
                    Card(title:"04 / Анализ папок и приложений"){
                        HStack{
                            Button("Размер выбранной папки"){model.summarizeFolder()}.disabled(model.auditBusy)
                            Button("Приложения в папке"){model.listApps()}.disabled(model.auditBusy)
                        }
                        if !model.auditText.isEmpty {Text(model.auditText).font(.caption).foregroundStyle(ash)}
                        if !model.inventory.isEmpty {
                            ScrollView{VStack(alignment:.leading,spacing:4){ForEach(Array(model.inventory.enumerated()),id:\.offset){_,entry in Text(entry).font(.system(size:10,design:.monospaced)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)}}}.frame(maxHeight:150)
                        }
                        Text("Логические размеры обычных файлов, до 100 000 элементов или 10 секунд; без скрытых элементов, пакетов и перехода по ссылкам. Не оценка освобождаемого места.").font(.caption).foregroundStyle(ash)
                        Divider()
                        Text("Проверка возможного остатка").font(.system(size:12,weight:.semibold,design:.monospaced))
                        TextField("Точный сторонний bundle ID",text:$model.candidateID)
                        Button("Проверить выбранную папку"){model.checkCandidate()}
                        if !model.candidateText.isEmpty{Text(model.candidateText).font(.caption).foregroundStyle(ash)}
                        Text("Не выполняется глобальный поиск остатков или очистка. Проверка только вручную выбранной папки и регистрации приложения.").font(.caption).foregroundStyle(ash)
                    }
                    Card(title:"05 / План обслуживания"){
                        DisclosureGroup("Открыть план",isExpanded:$showPlan){
                        VStack(alignment:.leading,spacing:8){Text("1. Убедитесь, что резервная копия свежая.\n2. Проверьте обновления без автоматической установки.\n3. Оцените свободное место и нагрузку.\n4. При ошибках диска изучите сообщение и руководство Apple, затем вручную решите, запускать ли Первую помощь.").font(.system(size:12)).lineSpacing(5).fixedSize(horizontal:false,vertical:true)
                        Text("Без автоочистки, ремонта и перезапуска.").font(.caption).foregroundStyle(ash)
                        }.padding(.top,7)
                        }.animation(reduceMotion ? nil:.easeInOut(duration:0.22),value:showPlan)
                    }
                }.padding(.horizontal,20).padding(.bottom,16)
            }
            Text(model.message).font(.system(size:11,design:.monospaced)).foregroundStyle(ash).lineLimit(3).frame(maxWidth:.infinity,alignment:.leading).padding(14).background(panelColor).contentTransition(reduceMotion ? .identity:.opacity).animation(reduceMotion ? nil:.easeInOut(duration:0.2),value:model.message)
        }.frame(minWidth:610,minHeight:560).background(graphite).foregroundStyle(silver).preferredColorScheme(.dark).transaction{if reduceMotion{$0.animation=nil;$0.disablesAnimations=true}}
    }
    func metric(_ key:String,_ value:String)->some View {
        VStack(alignment:.leading,spacing:6){Text(key).font(.caption).foregroundStyle(ash);Text(value).font(.system(size:17,weight:.semibold,design:.monospaced)).lineLimit(1).minimumScaleFactor(0.6)}.frame(maxWidth:.infinity,alignment:.leading)
    }
}
func selfTest()->Bool {
    let facts=SystemFacts.sample()
    guard !facts.version.isEmpty,facts.uptime>=0,
          SystemFacts.duration(90061)=="1 д · 1 ч · 1 мин",
          SystemFacts.duration(Double.nan)=="—",
          FileDigest.hex(SHA256.hash(data:Data("abc".utf8)))=="ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
          FileDigest.normalize(String(repeating:"A",count:64))==String(repeating:"a",count:64),
          FileDigest.normalize("not a hash")==nil,
          Tool.allCases.count==7,Tool.disk.bundle=="com.apple.DiskUtility",Tool.monitor.bundle=="com.apple.ActivityMonitor",
          Tool.backup.bundle=="com.apple.systempreferences" else{return false}
    if let free=facts.free,free<0{return false}
    print("PASS: safe system metadata, uptime formatting, known SHA-256 vector, expected checksum validation, seven fixed native UI targets; no live file selection or system maintenance initiated.")
    return true
}
func auditTest()->Bool {
    let dir=FileManager.default.temporaryDirectory.appendingPathComponent("maintenance-test-"+UUID().uuidString)
    do{
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:false);defer{try? FileManager.default.removeItem(at:dir)}
        let candidate=dir.appendingPathComponent("org.example.app")
        try FileManager.default.createDirectory(at:candidate,withIntermediateDirectories:false)
        try Data([1,2,3]).write(to:candidate.appendingPathComponent("test"))
        try Data([1,2]).write(to:candidate.appendingPathComponent(".hidden"))
        try FileManager.default.createSymbolicLink(at:candidate.appendingPathComponent("link"),withDestinationURL:candidate.appendingPathComponent("test"))
        guard let result=DirectoryAudit.summarize(candidate),result.count==1,result.bytes==3,result.skipped==1,
            DirectoryAudit.summarize(candidate,maxItems:0)?.partial==true,
            DirectoryAudit.exactCandidate(candidate,id:"org.example.app"),!DirectoryAudit.exactCandidate(candidate,id:"org.example.other"),
            !DirectoryAudit.validBundleID("com.apple.finder"),!DirectoryAudit.validBundleID("../secret"),DirectoryAudit.validBundleID("org.example.app"),
            DirectoryAudit.metadataInventory(candidate)==[] else{return false}
    }catch{return false}
    print("PASS: synthetic selected folder, bounded metadata-only bytes, hidden/symlink exclusion, exact candidate validation, inventory; no personal scan.")
    return true
}
if CommandLine.arguments.contains("--self-test"){exit(selfTest() && auditTest() ? 0 : 1)}
if CommandLine.arguments.contains("--preview-test"){
    _=NSApplication.shared;NSApp.setActivationPolicy(.prohibited)
    let model=Maintenance();model.auditText="Синтетический результат";model.inventory=["Пример · org.example.app"];model.candidateText="Только кандидат, ничего не удалено"
    let host=NSHostingController(rootView:MaintenanceView(model:model));host.sizingOptions=[]
    let panel=NSWindow(contentRect:NSRect(x:0,y:0,width:690,height:780),styleMask:[.titled,.closable],backing:.buffered,defer:false)
    panel.isReleasedWhenClosed=false;panel.contentViewController=host;panel.setContentSize(NSSize(width:690,height:780));host.view.layoutSubtreeIfNeeded()
    guard let rep=host.view.bitmapImageRepForCachingDisplay(in:host.view.bounds),!panel.isVisible else{exit(1)}
    host.view.cacheDisplay(in:host.view.bounds,to:rep);panel.close()
    print("PASS: actual hidden SwiftUI dashboard render with synthetic analysis results.")
    exit(0)
}
final class Delegate:NSObject,NSApplicationDelegate {
    var window:NSWindow?
    func applicationDidFinishLaunching(_ note:Notification){
        let view=MaintenanceView(model:Maintenance())
        let w=NSWindow(contentRect:NSRect(x:0,y:0,width:690,height:780),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
        w.title="Macintosh Maintenance";w.contentView=NSHostingView(rootView:view);w.center();w.makeKeyAndOrderFront(nil);window=w
        let menu=NSMenu();let item=NSMenuItem();menu.addItem(item);let appMenu=NSMenu();appMenu.addItem(withTitle:"Завершить Macintosh Maintenance",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q");item.submenu=appMenu;NSApplication.shared.mainMenu=menu
        NSApplication.shared.activate(ignoringOtherApps:true)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool {true}
}
let app=NSApplication.shared
let delegate=Delegate()
app.delegate=delegate
app.setActivationPolicy(.regular)
app.run()
