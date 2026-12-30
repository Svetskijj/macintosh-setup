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
final class Maintenance:ObservableObject {
    @Published var facts=SystemFacts.sample()
    @Published var message="Ничего не изменено."
    @Published var digest=""
    @Published var expected=""
    @Published var hashing=false
    @Published var guide:Tool?=nil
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
private let graphite=Color(red:0.095,green:0.10,blue:0.105)
private let panelColor=Color(red:0.15,green:0.155,blue:0.16)
private let ash=Color(red:0.67,green:0.69,blue:0.70)
private let silver=Color(red:0.88,green:0.89,blue:0.88)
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
struct Card<C:View>:View {
    let title:String
    @ViewBuilder let content:C
    var body:some View {VStack(alignment:.leading,spacing:9){Text(title.uppercased()).font(.system(size:11,weight:.bold,design:.monospaced)).foregroundStyle(ash);content}.padding(14).frame(maxWidth:.infinity,alignment:.leading).background(panelColor,in:RoundedRectangle(cornerRadius:13)).overlay(RoundedRectangle(cornerRadius:13).stroke(ash.opacity(0.18),lineWidth:1))}
}
struct MaintenanceView:View {
    @ObservedObject var model:Maintenance
    var body:some View {
        VStack(spacing:0){
            HStack(spacing:13){
                PixelMac().frame(width:42,height:52)
                VStack(alignment:.leading,spacing:4){
                    Text("MACINTOSH").font(.system(size:11,weight:.bold,design:.monospaced)).tracking(3).foregroundStyle(ash)
                    Text("Maintenance").font(.system(size:28,weight:.semibold,design:.monospaced))
                    Text("Контроль · Обслуживание · Ручные действия").font(.system(size:11,design:.monospaced)).foregroundStyle(ash)
                }
                Spacer()
                Button{model.refresh()}label:{Label("Обновить",systemImage:"arrow.clockwise")}.controlSize(.large)
            }.padding(20)
            ScrollView {
                VStack(spacing:12){
                    Card(title:"01 / Система"){
                        HStack(alignment:.top,spacing:20){
                            metric("macOS",model.facts.version)
                            metric("Время работы",SystemFacts.duration(model.facts.uptime))
                            metric("Доступно на томе",model.facts.freeText)
                        }
                        Text("Доступная ёмкость по системной оценке, не объём файлов для удаления.").font(.caption).foregroundStyle(ash)
                    }
                    Card(title:"02 / Проверки и обслуживание"){
                        LazyVGrid(columns:[GridItem(.adaptive(minimum:185),spacing:8)],alignment:.leading,spacing:8){
                            ForEach(Tool.allCases,id:\.self){tool in
                                Button{model.open(tool)}label:{
                                    HStack{Image(systemName:tool.symbol).frame(width:19);Text(tool.title);Spacer();Image(systemName:"arrow.up.right").font(.caption)}
                                        .font(.system(size:11,weight:.semibold,design:.monospaced)).padding(8).frame(maxWidth:.infinity,alignment:.leading)
                                }.buttonStyle(.borderless).background(Color.white.opacity(0.06),in:RoundedRectangle(cornerRadius:6)).help(tool.guide)
                            }
                        }
                        Text(model.guide?.guide ?? "Выберите средство, чтобы увидеть безопасный порядок действий.").font(.system(size:11)).foregroundStyle(ash).fixedSize(horizontal:false,vertical:true)
                        Divider()
                        Text("Брандмауэр • FileVault • Time Machine").font(.system(size:11,weight:.semibold,design:.monospaced))
                        Text("Статус не подтверждён: проверьте его в штатных Настройках. Приложение не запрашивает права администратора и не читает пути резервных копий.").font(.caption).foregroundStyle(ash).fixedSize(horizontal:false,vertical:true)
                    }
                    Card(title:"03 / Контрольная сумма SHA-256"){
                        Button{model.selectFile()}label:{Label(model.hashing ? "Вычисление…" : "Выбрать один файл",systemImage:"doc.badge.plus")}.disabled(model.hashing)
                        if model.hashing {ProgressView().controlSize(.small)}
                        if !model.digest.isEmpty {
                            Text(model.digest).font(.system(size:12,design:.monospaced)).textSelection(.enabled).fixedSize(horizontal:false,vertical:true)
                            TextField("Ожидаемая SHA-256 (необязательно)",text:$model.expected)
                            if !model.expected.isEmpty {Text(FileDigest.normalize(model.expected).map{$0==model.digest ? "Совпадает" : "Не совпадает"} ?? "Введите 64 шестнадцатеричных символа").font(.caption).foregroundStyle(ash)}
                        }
                        Text("Локальная проверка целостности по вашему выбору. Не удостоверяет происхождение файла.").font(.caption).foregroundStyle(ash)
                    }
                    Card(title:"04 / План обслуживания"){
                        Text("1. Убедитесь, что резервная копия свежая.\n2. Проверьте обновления без автоматической установки.\n3. Оцените свободное место и нагрузку.\n4. При ошибках диска изучите сообщение и руководство Apple, затем вручную решите, запускать ли Первую помощь.").font(.system(size:12)).lineSpacing(5).fixedSize(horizontal:false,vertical:true)
                        Text("Никакой очистки кэшей, ремонта, изменения настроек или перезапуска автоматически.").font(.caption).foregroundStyle(ash)
                    }
                }.padding(.horizontal,20).padding(.bottom,16)
            }
            Text(model.message).font(.system(size:11,design:.monospaced)).foregroundStyle(ash).lineLimit(3).frame(maxWidth:.infinity,alignment:.leading).padding(14).background(panelColor)
        }.frame(minWidth:610,minHeight:560).background(graphite).foregroundStyle(silver).preferredColorScheme(.dark)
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
if CommandLine.arguments.contains("--self-test"){exit(selfTest() ? 0 : 1)}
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
