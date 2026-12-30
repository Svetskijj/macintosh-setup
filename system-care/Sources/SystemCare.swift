import SwiftUI
import Foundation
import Network
import Combine
#if os(macOS)
import AppKit
import Darwin
import IOKit.ps
import UniformTypeIdentifiers
#elseif os(iOS)
import UIKit
#elseif os(watchOS)
import WatchKit
#endif

struct StatusSnapshot: Codable {
    var cpu: Double? = nil
    var ramBytes: UInt64 = ProcessInfo.processInfo.physicalMemory
    var memoryPressure = "Нет события"
    var diskFree:Int64? = nil
    var diskTotal:Int64? = nil
    var network = "Проверка…"
    var battery: Int? = nil
    var thermal = "—"
    var updated = Date()
}
func gigabytes(_ n:Int64?)->String{
    guard let n else{return "—"}
    return String(format:"%.1f ГБ",Double(n)/1_000_000_000)
}
func heat()->String {
    switch ProcessInfo.processInfo.thermalState {
    case .nominal:return "Норма"
    case .fair:return "Повышено"
    case .serious:return "Высокая нагрузка"
    case .critical:return "Критическая"
    @unknown default:return "Неизвестно"
    }
}
#if os(macOS)
final class CPUSampler {
    var prior:[UInt32]?
    func read()->Double? {
        var info=host_cpu_load_info()
        var count=mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size/MemoryLayout<integer_t>.size)
        let result=withUnsafeMutablePointer(to:&info){ptr in ptr.withMemoryRebound(to:integer_t.self,capacity:Int(count)){host_statistics(mach_host_self(),HOST_CPU_LOAD_INFO,$0,&count)}}
        guard result==KERN_SUCCESS else{return nil}
        let ticks=[info.cpu_ticks.0,info.cpu_ticks.1,info.cpu_ticks.2,info.cpu_ticks.3]
        defer{prior=ticks}
        guard let old=prior else{return nil}
        let delta=zip(ticks,old).map{UInt64($0.0 &- $0.1)}
        let total=delta.reduce(0,+)
        guard total>0 else{return nil}
        // HOST_CPU_LOAD_INFO order: user, system, idle, nice.
        return 100*Double(delta[0]+delta[1]+delta[3])/Double(total)
    }
}
func batteryLevel()->Int?{
    guard let blob=IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
          let sources=IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else{return nil}
    for item in sources {
        guard let desc=IOPSGetPowerSourceDescription(blob,item)?.takeUnretainedValue() as? [String:Any],
            let current=desc[kIOPSCurrentCapacityKey] as? NSNumber,let maximum=desc[kIOPSMaxCapacityKey] as? NSNumber,maximum.doubleValue>0 else{continue}
        if let sourceType=desc[kIOPSTypeKey] as? String,sourceType != kIOPSInternalBatteryType{continue}
        return Int(max(0,min(100,100*current.doubleValue/maximum.doubleValue)).rounded())
    }
    return nil
}
#elseif os(iOS)
func batteryLevel()->Int? {
    let d=UIDevice.current
    let level=d.batteryLevel
    return level<0 ? nil:Int((level*100).rounded())
}
#elseif os(watchOS)
func batteryLevel()->Int? {
    let d=WKInterfaceDevice.current()
    let level=d.batteryLevel
    return level<0 ? nil:Int((level*100).rounded())
}
#endif

final class Monitor:ObservableObject {
    static let shared=Monitor()
    @Published var snapshot=StatusSnapshot()
    private let path=NWPathMonitor()
    private var timer:Timer?
    private var cadence:TimeInterval=0
    #if os(macOS)
    private let sampler=CPUSampler()
    private var memorySource:DispatchSourceMemoryPressure?
    #endif
    private var running=false
    func start(){
        guard !running else{return};running=true
        #if os(iOS)
        UIDevice.current.isBatteryMonitoringEnabled=true
        #elseif os(watchOS)
        WKInterfaceDevice.current().isBatteryMonitoringEnabled=true
        #endif
        path.pathUpdateHandler={[weak self] p in
            let status:String
            if p.status != .satisfied {status="Нет соединения"}
            else if p.usesInterfaceType(.wifi){status="Wi-Fi"}
            else if p.usesInterfaceType(.wiredEthernet){status="Ethernet"}
            else if p.usesInterfaceType(.cellular){status="Мобильная сеть"}
            else{status="Подключено"}
            DispatchQueue.main.async{self?.snapshot.network=status}
        }
        path.start(queue:DispatchQueue(label:"local.systemcare.path"))
        #if os(macOS)
        let source=DispatchSource.makeMemoryPressureSource(eventMask:[.normal,.warning,.critical],queue:.main)
        source.setEventHandler{[weak self,weak source] in
            guard let source else{return}
            let events=source.data
            self?.snapshot.memoryPressure=events.contains(.critical) ? "Критическое" : events.contains(.warning) ? "Повышенное" : "Нормальное"
        }
        memorySource=source;source.activate()
        #endif
        sample()
        #if os(macOS)
        setCadence(NSApp.isActive ? 5:15)
        #else
        setCadence(5)
        #endif
    }
    // One timer for the snapshot; subscribers update menus without their own polling.
    func setCadence(_ interval:TimeInterval){
        guard running else{return}
        if cadence==interval && (interval==0 || timer?.isValid==true){return}
        timer?.invalidate();timer=nil;cadence=interval
        if interval>0 {
            let t=Timer.scheduledTimer(withTimeInterval:interval,repeats:true){[weak self]_ in self?.sample()}
            t.tolerance=min(2,interval*0.2);timer=t
        }
    }
    func sample(){
        var s=snapshot
        #if os(macOS)
        s.cpu=sampler.read()
        #endif
        let home=URL(fileURLWithPath:NSHomeDirectory(),isDirectory:true)
        if let values=try? home.resourceValues(forKeys:[.volumeAvailableCapacityKey,.volumeTotalCapacityKey]){
            s.diskFree=values.volumeAvailableCapacity.map(Int64.init)
            s.diskTotal=values.volumeTotalCapacity.map(Int64.init)
        }
        s.battery=batteryLevel()
        s.thermal=heat();s.updated=Date()
        snapshot=s
    }
}
#if os(macOS)
struct CacheSummary {
    var bytes:Int64=0
    var files=0
    var partial=false
}
enum PreviewError:LocalizedError {
    case invalid
    var errorDescription:String?{"Выберите одну обычную папку приложения непосредственно внутри ~/Library/Caches. Вложенные ссылки и весь каталог Caches не допускаются."}
}
// No private content, no filenames displayed, no following symlinks, no writes/deletion.
func validatedCacheRoot(_ chosen:URL,base:URL)throws->URL{
    let u=chosen.standardizedFileURL, b=base.standardizedFileURL
    guard !u.lastPathComponent.hasPrefix("."), u.deletingLastPathComponent().path == b.path,
          u.resolvingSymlinksInPath().path == u.path,
          b.resolvingSymlinksInPath().path == b.path,
          let v=try? u.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey]),v.isDirectory==true,v.isSymbolicLink != true else{throw PreviewError.invalid}
    return u
}
func cachePreview(_ chosen:URL,base:URL,limit:Int=15_000,timeout:Double=2.5)throws->CacheSummary{
    let u=try validatedCacheRoot(chosen,base:base)
    let keys:Set<URLResourceKey>=[.isDirectoryKey,.isSymbolicLinkKey,.isRegularFileKey,.totalFileAllocatedSizeKey,.fileAllocatedSizeKey]
    var result=CacheSummary()
    guard let items=FileManager.default.enumerator(at:u,includingPropertiesForKeys:Array(keys),options:[.skipsHiddenFiles,.skipsPackageDescendants],errorHandler:{_,_ in result.partial=true;return true}) else{throw PreviewError.invalid}
    let start=Date();var entries=0
    while let url=items.nextObject() as? URL {
        entries+=1
        if entries>limit || Date().timeIntervalSince(start)>timeout {result.partial=true;break}
        guard let v=try? url.resourceValues(forKeys:keys) else{result.partial=true;items.skipDescendants();continue}
        if v.isSymbolicLink==true {items.skipDescendants();continue}
        // Re-check canonical path as well, never descend into a link.
        guard url.resolvingSymlinksInPath().path==url.standardizedFileURL.path else{items.skipDescendants();continue}
        if v.isRegularFile==true{
            result.files+=1
            let n=Int64(max(0,v.totalFileAllocatedSize ?? v.fileAllocatedSize ?? 0))
            if result.bytes<=Int64.max-n{result.bytes+=n}else{result.partial=true;break}
        }
    }
    return result
}
struct LeftoverSummary {var matched=0;var registered=0;var candidates=0;var partial=false}
func leftoverPreview(base:URL,limit:Int=300,timeout:Double=2.5,resolver:(String)->Bool)throws->LeftoverSummary{
    let b=base.standardizedFileURL
    guard b.resolvingSymlinksInPath().path==b.path,
          let v=try? b.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey]),v.isDirectory==true,v.isSymbolicLink != true else{throw PreviewError.invalid}
    let keys:[URLResourceKey]=[.isDirectoryKey,.isSymbolicLinkKey]
    var report=LeftoverSummary()
    guard let dirs=FileManager.default.enumerator(at:b,includingPropertiesForKeys:keys,options:[.skipsSubdirectoryDescendants,.skipsHiddenFiles,.skipsPackageDescendants],errorHandler:{_,_ in report.partial=true;return true}) else{throw PreviewError.invalid}
    // Strict conventional reverse-DNS prefixes only; no file/contents inspected or names returned.
    let pattern=try! NSRegularExpression(pattern:"^(com|org|net|io|dev|app)\\.[A-Za-z0-9][A-Za-z0-9_-]*(\\.[A-Za-z0-9][A-Za-z0-9_-]*)+$")
    let start=Date();var seen=0
    while let u=dirs.nextObject() as? URL{
        seen+=1
        if seen>limit || Date().timeIntervalSince(start)>timeout{report.partial=true;break}
        dirs.skipDescendants()
        guard u.deletingLastPathComponent().standardizedFileURL.path==b.path,
              u.resolvingSymlinksInPath().path==u.standardizedFileURL.path,
              let v=try? u.resourceValues(forKeys:Set(keys)),v.isDirectory==true,v.isSymbolicLink != true else{continue}
        let id=u.lastPathComponent
        guard id.utf8.count<=180,pattern.firstMatch(in:id,range:NSRange(id.startIndex...,in:id)) != nil else{continue}
        report.matched+=1
        if resolver(id){report.registered+=1}else{report.candidates+=1}
    }
    return report
}

#endif

private let ink=Color(white:0.06),paper=Color(white:0.91),canvas=Color(white:0.68)
// A restrained local feedback animation. Nothing animates continuously.
struct CareButtonStyle:ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration:Configuration)->some View {
        CareButtonBody(configuration:configuration,reduceMotion:reduceMotion)
    }
}
private struct CareButtonBody:View{
    let configuration:ButtonStyle.Configuration
    let reduceMotion:Bool
    @Environment(\.isEnabled) private var enabled
    @State private var hovering=false
    var body:some View {
        let surface=configuration.label
            .font(.system(size:12,weight:.semibold,design:.monospaced))
            .padding(.horizontal,12).padding(.vertical,8)
            .frame(minHeight:33)
            .foregroundStyle(ink.opacity(enabled ? 1:0.42))
            .background((configuration.isPressed ? Color(white:0.69):hovering ? Color(white:0.78):Color(white:0.86)),in:RoundedRectangle(cornerRadius:5))
            .overlay(RoundedRectangle(cornerRadius:5).stroke(ink.opacity(enabled ? 0.7:0.25),lineWidth:1))
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.985:1)
            .animation(reduceMotion ? nil:.easeOut(duration:0.14),value:configuration.isPressed)
            .animation(reduceMotion ? nil:.easeOut(duration:0.14),value:hovering)
        #if os(macOS)
        surface.onHover{hovering=$0}
        #else
        surface
        #endif
    }
}
struct Panel<Content:View>:View {
    let title:String
    @ViewBuilder var content:Content
    var body:some View {
        VStack(alignment:.leading,spacing:0){
            HStack(spacing:6){
                Rectangle().stroke(ink,lineWidth:1).frame(width:9,height:9)
                Text(title).font(.system(size:11,weight:.bold,design:.monospaced))
                Spacer()
                VStack(spacing:2){ForEach(0..<3){_ in Rectangle().fill(ink).frame(height:1)}}.frame(width:28)
            }.padding(7).background(Color(white:0.80))
            Rectangle().fill(ink).frame(height:1)
            content.padding(10)
        }.background(Rectangle().fill(paper).shadow(color:ink.opacity(0.65),radius:0,x:2,y:2)).foregroundStyle(ink)
            .overlay(Rectangle().stroke(ink,lineWidth:1.5))
    }
}
struct Metric:View{
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let title:String;let value:String;var fraction:Double?=nil;var icon:String?=nil
    var body:some View{
        VStack(alignment:.leading,spacing:4){
            HStack{
                HStack(spacing:4){if let icon{Image(systemName:icon).accessibilityHidden(true)};Text(title)}.font(.system(size:11,weight:.bold,design:.monospaced))
                Spacer(minLength:4)
                Text(value).font(.system(size:14,weight:.semibold,design:.monospaced)).multilineTextAlignment(.trailing).lineLimit(2).minimumScaleFactor(0.75).contentTransition(reduceMotion ? .identity:.numericText())
            }
            if let fraction {
                GeometryReader{g in HStack(spacing:0){Rectangle().fill(ink).frame(width:g.size.width*max(0,min(1,fraction)));Spacer(minLength:0)}}.frame(height:7)
                    .overlay(Rectangle().stroke(ink,lineWidth:1))
                    .animation(reduceMotion ? nil:.easeInOut(duration:0.2),value:fraction)
            }
        }
        .padding(.vertical,2)
        .animation(reduceMotion ? nil:.easeInOut(duration:0.2),value:value)
    }
}
struct Dashboard:View {
    #if !os(macOS)
    @Environment(\.scenePhase) private var scenePhase
    #endif
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject var monitor=Monitor.shared
    #if os(macOS)
    @State var picking=false
    @State var previewText="Не запущено: ничего не сканируется автоматически."
    @State var previewing=false
    @State var leftoverText="Не запущено: ничего не сканируется автоматически."
    @State var detecting=false
    @State private var showCache=false
    @State private var showLeftovers=false
    @State private var showTools=false
    #endif
    var body:some View{
        let s=monitor.snapshot
        ScrollView{
            VStack(alignment:.leading,spacing:12){
                HStack(alignment:.center){
                    VStack(alignment:.leading,spacing:2){
                        Text("SYSTEM CARE").font(.system(size:10,weight:.bold,design:.monospaced)).tracking(1)
                        Text("Система").font(.system(size:25,weight:.bold,design:.monospaced))
                    }
                    Spacer()
                    Button{monitor.sample()}label:{Image(systemName:"arrow.clockwise").font(.system(size:15,weight:.semibold))}
                        .buttonStyle(CareButtonStyle()).accessibilityLabel("Обновить показатели")
                }
                Panel(title:"01 / СОСТОЯНИЕ"){
                    VStack(spacing:8){
                        #if os(macOS)
                        Metric(title:"CPU",value:s.cpu.map{String(format:"%.0f%%",$0)} ?? "Измерение…",fraction:s.cpu.map{$0/100},icon:"cpu")
                        Metric(title:"Давление RAM",value:s.memoryPressure,icon:"gauge").accessibilityLabel("Последнее событие давления памяти: "+s.memoryPressure)
                        #endif
                        Metric(title:"RAM",value:gigabytes(Int64(s.ramBytes)),icon:"memorychip").accessibilityLabel("Физическая оперативная память: "+gigabytes(Int64(s.ramBytes)))
                        Metric(title:"Свободно",value:gigabytes(s.diskFree),fraction: {if let f=s.diskFree,let t=s.diskTotal,t>0{return Double(f)/Double(t)};return nil}(),icon:"internaldrive").accessibilityLabel("Свободное место на диске: "+gigabytes(s.diskFree))
                        Metric(title:"Диск",value:gigabytes(s.diskTotal),icon:"externaldrive")
                        Metric(title:"Батарея",value:s.battery.map{String($0)+"%"} ?? "Недоступно",fraction:s.battery.map{Double($0)/100},icon:"battery.50")
                        Metric(title:"Сеть",value:s.network,icon:"network")
                        Metric(title:"Нагрев",value:s.thermal,icon:"thermometer").accessibilityLabel("Тепловое состояние: "+s.thermal)
                        Text(s.updated.formatted(.dateTime.hour().minute().second())).font(.system(size:10,design:.monospaced)).accessibilityLabel("Последнее обновление, "+s.updated.formatted(.dateTime.hour().minute().second()))
                    }
                }
                #if os(macOS)
                Panel(title:"02 / КЕШ"){
                    DisclosureGroup("Выбрать и оценить кеш",isExpanded:$showCache){
                    VStack(alignment:.leading,spacing:8){
                        Text("Одна папка ~/Library/Caches: только объём и число файлов. Без содержимого, имён и ссылок.").font(.caption)
                        Text(previewText).font(.system(size:12,design:.monospaced))
                        Button(previewing ? "Подсчёт…":"Выбрать папку кеша…"){picking=true}.buttonStyle(CareButtonStyle()).disabled(previewing)
                        Text("Ограниченная оценка, не объём для удаления. Ничего не удаляется.").font(.caption)
                    }.padding(.top,7)
                    }.animation(reduceMotion ? nil:.easeInOut(duration:0.22),value:showCache)
                }
                Panel(title:"03 / ОСТАТКИ"){
                    DisclosureGroup("Проверить возможные остатки",isExpanded:$showLeftovers){
                    VStack(alignment:.leading,spacing:8){
                        Text("Прямые папки ~/Library/Caches и регистрация приложений. Без чтения содержимого и других папок; имена не выводятся.").font(.caption)
                        Text(leftoverText).font(.system(size:12,design:.monospaced))
                        Button(detecting ? "Проверка…":"Проверить возможные остатки"){detectLeftovers()}.buttonStyle(CareButtonStyle()).disabled(detecting)
                        Button("Открыть папку Caches в Finder"){NSWorkspace.shared.open(FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches",isDirectory:true))}.buttonStyle(CareButtonStyle())
                        Text("Нет регистрации ≠ можно удалить. Возможны работающие компоненты и внешние тома.").font(.caption)
                    }.padding(.top,7)
                    }.animation(reduceMotion ? nil:.easeInOut(duration:0.22),value:showLeftovers)
                }
                Panel(title:"04 / ИНСТРУМЕНТЫ"){
                    DisclosureGroup("Открыть инструменты macOS",isExpanded:$showTools){
                    VStack(alignment:.leading,spacing:6){
                        Button("Мониторинг системы"){launchApp(bundle:"com.apple.ActivityMonitor")}.buttonStyle(CareButtonStyle())
                        Button("Настройки системы → Хранилище"){launchApp(bundle:"com.apple.systempreferences")}.buttonStyle(CareButtonStyle())
                        if let url=moleURL(){Button("Открыть установленный Mole"){launchURL(url)}.buttonStyle(CareButtonStyle())}
                        Text("Открываются по нажатию. Очистка, удаление приложений, cookies и сессий не выполняются.").font(.caption)
                    }.padding(.top,7)
                    }.animation(reduceMotion ? nil:.easeInOut(duration:0.22),value:showTools)
                }
                #else
                Text("На iPhone и Watch — только доступные показатели. Системной очистки нет.").font(.caption)
                #endif
                Text("Только чтение • без очистки и передачи данных.").font(.caption)
            }.padding(13).foregroundStyle(ink)
        }.background(canvas.ignoresSafeArea()).preferredColorScheme(.light)
        .transaction{if reduceMotion{$0.animation=nil;$0.disablesAnimations=true}}
        .onAppear{monitor.start()}
        #if !os(macOS)
        .onChange(of:scenePhase){_,phase in if phase == .active {monitor.setCadence(5);monitor.sample()}else{monitor.setCadence(0)}}
        #endif
        #if os(macOS)
        .frame(minWidth:450,minHeight:520)
        .fileImporter(isPresented:$picking,allowedContentTypes:[.folder]){r in
            switch r {
            case .success(let url):
                previewing=true;previewText="Подсчёт…"
                DispatchQueue.global(qos:.utility).async{
                    let access=url.startAccessingSecurityScopedResource()
                    defer{if access{url.stopAccessingSecurityScopedResource()}}
                    let base=FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches",isDirectory:true)
                    let text:String
                    do{let result=try cachePreview(url,base:base);text="\(gigabytes(result.bytes)), файлов: \(result.files)"+(result.partial ? " (частичная оценка)":"")}
                    catch{text="Папка не подходит или недоступна. Выберите одну папку приложения в ~/Library/Caches."}
                    DispatchQueue.main.async{previewText=text;previewing=false}
                }
            case .failure:previewText="Не выбрано."
            }
        }
        #endif
    }
    #if os(macOS)
    func detectLeftovers(){
        detecting=true;leftoverText="Проверка…"
        DispatchQueue.global(qos:.utility).async{
            let base=FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Caches",isDirectory:true)
            let message:String
            do{
                let report=try leftoverPreview(base:base){ NSWorkspace.shared.urlForApplication(withBundleIdentifier:$0) != nil }
                message="Проверено: \(report.matched); зарегистрировано: \(report.registered); без регистрации: \(report.candidates)"+(report.partial ? " (частично)":"")
            }catch{message="Не удалось безопасно проверить папку кешей."}
            DispatchQueue.main.async{detecting=false;leftoverText=message}
        }
    }
    #endif
}
#if os(macOS)
func launchApp(bundle:String){
    if let url=NSWorkspace.shared.urlForApplication(withBundleIdentifier:bundle){launchURL(url)}
}
func launchURL(_ url:URL){NSWorkspace.shared.openApplication(at:url,configuration:NSWorkspace.OpenConfiguration(),completionHandler:nil)}
func moleURL()->URL? {
    // Only the explicit installed app; no scanning or launch without a user click.
    let u=URL(fileURLWithPath:"/Applications/Mole.app",isDirectory:true)
    return FileManager.default.fileExists(atPath:u.path) ? u:nil
}
final class AppDelegate:NSObject,NSApplicationDelegate,NSMenuDelegate {
    private var item:NSStatusItem?
    private var cpuRow:NSMenuItem?
    private var diskRow:NSMenuItem?
    private var batteryRow:NSMenuItem?
    private var statusSubscription:AnyCancellable?
    func applicationDidFinishLaunching(_ note:Notification){
        Monitor.shared.start()
        let status=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
        item=status
        status.button?.title="CARE"
        status.button?.toolTip="Macintosh System Care"
        let menu=NSMenu()
        let cpu=NSMenuItem(title:"CPU —",action:nil,keyEquivalent:"")
        let disk=NSMenuItem(title:"Диск —",action:nil,keyEquivalent:"")
        let battery=NSMenuItem(title:"Батарея —",action:nil,keyEquivalent:"")
        self.cpuRow=cpu;self.diskRow=disk;self.batteryRow=battery
        menu.addItem(cpu);menu.addItem(disk);menu.addItem(battery);menu.addItem(.separator())
        let show=NSMenuItem(title:"Открыть System Care",action:#selector(showDashboard),keyEquivalent:"");show.target=self;menu.addItem(show)
        let a=NSMenuItem(title:"Мониторинг системы",action:#selector(activity),keyEquivalent:"");a.target=self;menu.addItem(a)
        let b=NSMenuItem(title:"Настройки системы",action:#selector(settings),keyEquivalent:"");b.target=self;menu.addItem(b)
        if moleURL() != nil{let m=NSMenuItem(title:"Открыть Mole",action:#selector(mole),keyEquivalent:"");m.target=self;menu.addItem(m)}
        menu.addItem(.separator())
        let quit=NSMenuItem(title:"Завершить System Care",action:#selector(terminate),keyEquivalent:"q");quit.target=self;menu.addItem(quit)
        menu.delegate=self;status.menu=menu
        statusSubscription=Monitor.shared.$snapshot.sink{[weak self] value in self?.updateMenu(value)}
        Monitor.shared.setCadence(NSApp.isActive ? 5:15)
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool{Monitor.shared.setCadence(15);return false}
    func applicationDidBecomeActive(_ notification:Notification){Monitor.shared.setCadence(5);Monitor.shared.sample()}
    func applicationDidResignActive(_ notification:Notification){Monitor.shared.setCadence(15)}
    func applicationDidHide(_ notification:Notification){Monitor.shared.setCadence(15)}
    func menuWillOpen(_ menu:NSMenu){Monitor.shared.setCadence(5);Monitor.shared.sample()}
    func menuDidClose(_ menu:NSMenu){Monitor.shared.setCadence(NSApp.isActive ? 5:15)}
    func updateMenu(_ s:StatusSnapshot){
        let cpu=s.cpu.map{String(format:"%.0f%%",$0)} ?? "—"
        let title="CARE "+cpu
        if item?.button?.title != title{item?.button?.title=title}
        let cpuText="CPU "+cpu,diskText="Диск свободно: "+gigabytes(s.diskFree),batteryText="Батарея: "+(s.battery.map{String($0)+"%"} ?? "—")
        if cpuRow?.title != cpuText{cpuRow?.title=cpuText}
        if diskRow?.title != diskText{diskRow?.title=diskText}
        if batteryRow?.title != batteryText{batteryRow?.title=batteryText}
    }
    @objc func showDashboard(){
        NSApp.activate(ignoringOtherApps:true)
        if let win=NSApp.windows.first(where:{$0.title=="Macintosh System Care"}){win.makeKeyAndOrderFront(nil)}
        else{
            let win=NSWindow(contentRect:NSRect(x:0,y:0,width:530,height:700),styleMask:[.titled,.closable,.miniaturizable,.resizable],backing:.buffered,defer:false)
            win.title="Macintosh System Care";win.contentView=NSHostingView(rootView:Dashboard());win.isReleasedWhenClosed=false;win.center();win.makeKeyAndOrderFront(nil)
        }
    }
    @objc func activity(){launchApp(bundle:"com.apple.ActivityMonitor")}
    @objc func settings(){launchApp(bundle:"com.apple.systempreferences")}
    @objc func mole(){if let u=moleURL(){launchURL(u)}}
    @objc func terminate(){NSApp.terminate(nil)}
}
func syntheticTest(){
    let fm=FileManager.default
    let base=fm.temporaryDirectory.appendingPathComponent("SystemCareTest-"+UUID().uuidString,isDirectory:true)
    defer{try? fm.removeItem(at:base)}
    try! fm.createDirectory(at:base,withIntermediateDirectories:true)
    let selected=base.appendingPathComponent("sample-cache",isDirectory:true), outside=base.appendingPathComponent("outside",isDirectory:true)
    try! fm.createDirectory(at:selected,withIntermediateDirectories:true);try! fm.createDirectory(at:outside,withIntermediateDirectories:true)
    try! Data(repeating:1,count:1024).write(to:selected.appendingPathComponent("synthetic"))
    try! Data(repeating:2,count:100_000).write(to:outside.appendingPathComponent("external"))
    try! fm.createSymbolicLink(at:selected.appendingPathComponent("link"),withDestinationURL:outside)
    let result=try! cachePreview(selected,base:base)
    precondition(result.files==1 && result.bytes>=0 && !result.partial)
    do{_ = try cachePreview(base,base:base);fatalError("broad root allowed")}catch{}
    do{_ = try cachePreview(selected.appendingPathComponent("link"),base:selected);fatalError("symlink allowed")}catch{}
    let capped=try! cachePreview(selected,base:base,limit:0);precondition(capped.partial)
    let candidate=base.appendingPathComponent("com.example.absent",isDirectory:true)
    let installed=base.appendingPathComponent("com.example.present",isDirectory:true)
    try! fm.createDirectory(at:candidate,withIntermediateDirectories:true)
    try! fm.createDirectory(at:installed,withIntermediateDirectories:true)
    try! fm.createSymbolicLink(at:base.appendingPathComponent("com.example.link"),withDestinationURL:outside)
    let ghosts=try! leftoverPreview(base:base){$0 == "com.example.present"}
    precondition(ghosts.matched==2 && ghosts.registered==1 && ghosts.candidates==1 && !ghosts.partial)
    let c=CPUSampler();_ = c.read();Thread.sleep(forTimeInterval:0.25)
    let cpu=c.read();precondition(cpu.map{(0...100).contains($0)} ?? false)
    let m=Monitor();m.sample();precondition(m.snapshot.ramBytes>0 && m.snapshot.diskFree.map{$0>=0}==true)
    print("PASS — real public CPU sample, physical RAM, volume, thermal and battery read; synthetic cache aggregate, broad-root rejection, symlink rejection, bounded scan, synthetic leftover counts and link exclusion. No user caches inspected.")
}
#endif
@main struct SystemCareApp:App{
    #if os(macOS)
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    init(){
        if CommandLine.arguments.contains("--self-test"){syntheticTest();exit(0)}
        if CommandLine.arguments.contains("--status-json"){
            let m=Monitor()
            m.sample();for _ in 0..<4 {Thread.sleep(forTimeInterval:0.25);m.sample();if m.snapshot.cpu != nil{break}}
            if let data=try? JSONEncoder().encode(m.snapshot),let message=String(data:data,encoding:.utf8){print(message)}
            exit(0)
        }
    }
    #endif
    var body:some Scene{
        WindowGroup("Macintosh System Care"){Dashboard()}
        #if os(macOS)
        .defaultSize(width:530,height:700)
        #endif
    }
}
