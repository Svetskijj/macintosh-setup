import SwiftUI
import Foundation
import Network
import Combine
#if os(macOS)
import AppKit
import Darwin
import IOKit.ps
import UniformTypeIdentifiers
import CryptoKit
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
    var uptime:TimeInterval? = nil
    var lowPower:Bool? = nil
    var updated = Date()
}
// In-memory only; bounded rolling readings, no logs and no new timer.
struct SessionReadings {
    private(set) var samples:[StatusSnapshot]=[]
    static let capacity=12
    mutating func record(_ sample:StatusSnapshot){
        if let last=samples.last,sample.updated<last.updated{samples=[]}
        samples.append(sample)
        if samples.count>Self.capacity{samples.removeFirst(samples.count-Self.capacity)}
    }
    mutating func reset(){samples=[]}
    var duration:Double?{guard let first=samples.first,let last=samples.last,samples.count>1 else{return nil};return max(0,last.updated.timeIntervalSince(first.updated))}
    var cpuValues:[Double]{samples.compactMap(\.cpu)}
    var cpuAverage:Double?{let values=cpuValues;return values.isEmpty ? nil:values.reduce(0,+)/Double(values.count)}
    var batteryChange:Int?{guard samples.count>1,let start=samples.first?.battery,let end=samples.last?.battery else{return nil};return end-start}
    var diskChange:Double?{guard samples.count>1,let start=samples.first?.diskFree,let end=samples.last?.diskFree else{return nil};return Double(end)-Double(start)}
}
func elapsedText(_ value:Double?)->String{
    guard let value,value>=0,value.isFinite else{return "—"}
    let seconds=Int(min(value,Double(Int.max/2)))
    if seconds>=86_400{return "\(seconds/86400) д \(seconds/3600%24) ч"}
    if seconds>=3600{return "\(seconds/3600) ч \(seconds/60%60) мин"}
    if seconds>=60{return "\(seconds/60) мин \(seconds%60) с"}
    return "\(seconds) с"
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
    private(set) var readings=SessionReadings()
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
        s.uptime=ProcessInfo.processInfo.systemUptime
        #if os(macOS) || os(iOS) || os(watchOS)
        s.lowPower=ProcessInfo.processInfo.isLowPowerModeEnabled
        #endif
        readings.record(s)
        snapshot=s
    }
    func resetReadings(){readings.reset();sample()}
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

// Cleanup is deliberately restricted to the compiler's regenerable BuildCache folders
// created inside our own projects. Never use general cachePreview results as cleanup targets.
enum OwnBuildCache: String, CaseIterable, Identifiable {
    case health="Health", care="System Care", studio="Studio"
    var id:String{rawValue}
    static func setupRoot(home:URL)->URL {
        let folder=Bundle.main.bundleURL.deletingLastPathComponent()
        if folder.lastPathComponent=="system-care" {return folder.deletingLastPathComponent()}
        return home.appendingPathComponent("Documents/Macintosh Setup",isDirectory:true)
    }
    func parent(home:URL)->URL {
        let root=Self.setupRoot(home:home)
        switch self{
        case .health:return root.appendingPathComponent("health",isDirectory:true)
        case .care:return root.appendingPathComponent("system-care",isDirectory:true)
        case .studio:return root.appendingPathComponent("studio",isDirectory:true)
        }
    }
    func verifiedParent(home:URL)throws->URL {
        let project=parent(home:home).standardizedFileURL
        guard project.path.hasPrefix(home.standardizedFileURL.path+"/") else{throw CleanupError.unsafe}
        _=try verifiedOwnedDirectory(project)
        let plist=project.appendingPathComponent("Info.plist")
        let stat=try metadata(plist)
        guard plist.resolvingSymlinksInPath().path==plist.path,kind(stat)==mode_t(S_IFREG),
              stat.st_uid==getuid(),stat.st_nlink==1,stat.st_size>0,stat.st_size<=131_072,
              let data=try? Data(contentsOf:plist),
              let obj=try? PropertyListSerialization.propertyList(from:data,format:nil) as? [String:Any],
              let actual=obj["CFBundleIdentifier"] as? String else{throw CleanupError.unsafe}
        let expected:String
        switch self {
        case .health:expected="local.macintosh.health.publicjournal"
        case .care:expected="local.macintosh.systemcare.public"
        case .studio:expected="local.pixelstudio.public"
        }
        guard actual==expected else{throw CleanupError.unsafe}
        return project
    }
}
enum CleanupError:LocalizedError {
    case unsafe, incomplete, changed, busy
    var errorDescription:String? {
        switch self {
        case .unsafe:return "Папка не проверена как наш кеш сборки. Ничего не перемещено."
        case .incomplete:return "Проверка неполная или есть неизвестные файлы. Очистка недоступна."
        case .changed:return "Кеш изменился после предпросмотра. Повторите проверку."
        case .busy:return "Закройте Xcode и завершите сборки перед очисткой."
        }
    }
}
struct BuildCachePlan:Equatable{
    let bytes:Int64
    let files:Int
    let entries:Int
    let fingerprint:String
    let device:Int64
    let inode:UInt64
    let rootModifiedSeconds:Int64
    let rootModifiedNanos:Int64
    let rootChangedSeconds:Int64
    let rootChangedNanos:Int64
}
func metadata(_ url:URL)throws->stat {
    var st=stat()
    let result=url.withUnsafeFileSystemRepresentation{p in p.map{lstat($0,&st)} ?? -1}
    guard result==0 else{throw CleanupError.unsafe}
    return st
}
func kind(_ st:stat)->mode_t {st.st_mode & mode_t(S_IFMT)}
func verifiedOwnedDirectory(_ url:URL,device:dev_t?=nil)throws->stat {
    let u=url.standardizedFileURL
    guard u.resolvingSymlinksInPath().path==u.path else{throw CleanupError.unsafe}
    let st=try metadata(u)
    guard kind(st)==mode_t(S_IFDIR),st.st_uid==getuid(),device.map({$0==st.st_dev}) ?? true else{throw CleanupError.unsafe}
    return st
}
func safeCompilerEntryName(_ name:String,isDirectory:Bool)->Bool {
    // Strict compiler artefact allowlist; hidden/unknown/lock/temp and document names fail closed.
    guard name.utf8.count<=200,!name.hasPrefix("."),name.range(of:"^[A-Za-z0-9_][A-Za-z0-9_.-]*$",options:.regularExpression) != nil else{return false}
    if isDirectory {
        // Clang/Swift module cache uses hashed directories, not browser/auth/session/profile folders.
        return name.range(of:"^[A-Za-z0-9_-]+$",options:.regularExpression) != nil &&
          name.range(of:"browser|cookie|login|auth|profile|credential|keychain|session|secret|security",options:[.regularExpression,.caseInsensitive]) == nil
          || name=="ModuleCache.noindex"
    }
    let ext=(name as NSString).pathExtension.lowercased()
    if name=="modules.timestamp" || name=="Session.modulevalidation"{return true}
    return ["pcm","swiftmodule","swiftdoc","swiftsourceinfo","swiftdeps","swiftinterface","pch","dia","d","modulemap","modulevalidation"].contains(ext)
}
func ownBuildCachePreview(project:URL,home:URL,limit:Int=15_000,timeout:Double=4)throws->BuildCachePlan{
    let p=project.standardizedFileURL,h=home.standardizedFileURL
    guard p.path.hasPrefix(h.path+"/"),p.path != h.path else{throw CleanupError.unsafe}
    let homeStat=try verifiedOwnedDirectory(h)
    var ancestor=h
    for component in p.path.dropFirst(h.path.count+1).split(separator:"/"){
        ancestor=ancestor.appendingPathComponent(String(component),isDirectory:true)
        _=try verifiedOwnedDirectory(ancestor,device:homeStat.st_dev)
    }
    let projectStat=try verifiedOwnedDirectory(p,device:homeStat.st_dev)
    let root=p.appendingPathComponent("BuildCache",isDirectory:true).standardizedFileURL
    let rootStat=try verifiedOwnedDirectory(root,device:projectStat.st_dev)
    var errorOccurred=false
    guard let items=FileManager.default.enumerator(at:root,includingPropertiesForKeys:[],options:[],errorHandler:{_,_ in errorOccurred=true;return false}) else{throw CleanupError.unsafe}
    let started=Date()
    var entries=0,files=0,bytes:Int64=0
    var tokens:[String]=[]
    while let u=items.nextObject() as? URL {
        entries+=1
        guard entries<=limit,Date().timeIntervalSince(started)<=timeout,!errorOccurred else{throw CleanupError.incomplete}
        let z=u.standardizedFileURL
        guard z.path.hasPrefix(root.path+"/"),z.resolvingSymlinksInPath().path==z.path else{items.skipDescendants();throw CleanupError.unsafe}
        let st=try metadata(z),type=kind(st)
        guard st.st_uid==getuid(),st.st_dev==rootStat.st_dev,
              type==mode_t(S_IFDIR) || type==mode_t(S_IFREG),
              safeCompilerEntryName(z.lastPathComponent,isDirectory:type==mode_t(S_IFDIR)) else{items.skipDescendants();throw CleanupError.incomplete}
        if type==mode_t(S_IFREG){
            guard st.st_nlink==1,st.st_blocks>=0,st.st_blocks<=Int64.max/512 else{throw CleanupError.unsafe}
            let allocated=Int64(st.st_blocks)*512
            guard bytes<=Int64.max-allocated else{throw CleanupError.incomplete}
            bytes+=allocated;files+=1
        }
        let rel=z.path.dropFirst(root.path.count+1)
        // Fingerprint metadata in memory only. No file contents, names or paths are output.
        tokens.append("\(rel)\u{0}\(st.st_ino)\u{0}\(st.st_size)\u{0}\(st.st_mtimespec.tv_sec)\u{0}\(st.st_mtimespec.tv_nsec)\u{0}\(st.st_ctimespec.tv_sec)\u{0}\(st.st_ctimespec.tv_nsec)")
    }
    guard !errorOccurred,let final=try? metadata(root),final.st_ino==rootStat.st_ino,final.st_dev==rootStat.st_dev,
      final.st_mtimespec.tv_sec==rootStat.st_mtimespec.tv_sec,final.st_mtimespec.tv_nsec==rootStat.st_mtimespec.tv_nsec else{throw CleanupError.changed}
    var sha=SHA256()
    sha.update(data:Data("\(rootStat.st_ino)|\(rootStat.st_mtimespec.tv_sec)|\(rootStat.st_mtimespec.tv_nsec)".utf8))
    for t in tokens.sorted(){sha.update(data:Data(t.utf8));sha.update(data:Data([0x0A]))}
    let fp=sha.finalize().map{String(format:"%02x",$0)}.joined()
    return BuildCachePlan(bytes:bytes,files:files,entries:entries,fingerprint:fp,device:Int64(rootStat.st_dev),inode:UInt64(rootStat.st_ino),rootModifiedSeconds:Int64(rootStat.st_mtimespec.tv_sec),rootModifiedNanos:Int64(rootStat.st_mtimespec.tv_nsec),rootChangedSeconds:Int64(rootStat.st_ctimespec.tv_sec),rootChangedNanos:Int64(rootStat.st_ctimespec.tv_nsec))
}
func revalidateOwnBuildCache(project:URL,home:URL,plan:BuildCachePlan)throws->URL{
    guard try ownBuildCachePreview(project:project,home:home)==plan else{throw CleanupError.changed}
    let root=project.appendingPathComponent("BuildCache",isDirectory:true).standardizedFileURL
    let st=try verifiedOwnedDirectory(root)
    guard Int64(st.st_dev)==plan.device,UInt64(st.st_ino)==plan.inode,Int64(st.st_mtimespec.tv_sec)==plan.rootModifiedSeconds,Int64(st.st_mtimespec.tv_nsec)==plan.rootModifiedNanos,Int64(st.st_ctimespec.tv_sec)==plan.rootChangedSeconds,Int64(st.st_ctimespec.tv_nsec)==plan.rootChangedNanos else{throw CleanupError.changed}
    return root
}
func trashOwnBuildCache(target:OwnBuildCache,confirmed:BuildCachePlan)throws->URL? {
    // No action unless a user has chosen one of our three hard-coded compiler caches and confirmed.
    // Avoid even a known safe move during a visible Xcode session. Users must finish CLI builds too.
    guard NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.dt.Xcode").isEmpty else{throw CleanupError.busy}
    let home=FileManager.default.homeDirectoryForCurrentUser
    let root=try revalidateOwnBuildCache(project:try target.verifiedParent(home:home),home:home,plan:confirmed)
    var trashURL:NSURL?
    try FileManager.default.trashItem(at:root,resultingItemURL:&trashURL)
    return trashURL as URL?
}
enum KnownWorkspace:String,CaseIterable,Identifiable{
    case setup="Macintosh Setup",launchers="Macintosh Launchers"
    var id:String{rawValue}
    func url(home:URL)->URL{
        self == .setup ? OwnBuildCache.setupRoot(home:home) : home.appendingPathComponent("Desktop/Macintosh Launchers",isDirectory:true)
    }
}
func openWorkspace(_ workspace:KnownWorkspace){
    let u=workspace.url(home:FileManager.default.homeDirectoryForCurrentUser).standardizedFileURL
    guard (try? verifiedOwnedDirectory(u)) != nil else{return}
    NSWorkspace.shared.open(u)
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
struct SessionPanel:View{
    let readings:SessionReadings
    let reset:()->Void
    func signed(_ value:Double,unit:String)->String{String(format:"%+.1f %@",value,unit)}
    var body:some View {
        VStack(alignment:.leading,spacing:7){
            HStack{Text("\(readings.samples.count)/\(SessionReadings.capacity) замеров").font(.caption);Spacer();Button(action:reset){Image(systemName:"arrow.counterclockwise")}.buttonStyle(CareButtonStyle()).accessibilityLabel("Начать новый локальный замер")}
            Text("Интервал: "+elapsedText(readings.duration)).font(.caption)
            #if os(macOS)
            if let average=readings.cpuAverage{
                Text("Среднее CPU: "+String(format:"%.0f%%",average)).font(.system(size:12,weight:.semibold,design:.monospaced))
                HStack(alignment:.bottom,spacing:3){
                    ForEach(Array(readings.samples.enumerated()),id:\.offset){_,sample in
                        VStack{Spacer(minLength:0);if let cpu=sample.cpu{Rectangle().fill(ink).frame(height:max(1,CGFloat(cpu)*0.4))}else{Rectangle().stroke(ink,lineWidth:0.6).frame(height:2)}}.frame(maxWidth:.infinity)
                    }
                }.frame(height:40)
                .accessibilityLabel("График замеров CPU, среднее "+String(format:"%.0f процентов",average))
            }
            #endif
            if let delta=readings.batteryChange{Text("Батарея: "+String(format:"%+d п.п.",delta)).font(.caption)}
            if let delta=readings.diskChange{Text("Свободное место: "+signed(delta/1_000_000_000,unit:"ГБ")).font(.caption)}
            Text("Последние 12 замеров только в памяти приложения. Изменение за интервал, не прогноз.").font(.caption)
        }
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
    @State private var showCleanup=false
    @State private var showWorkspace=false
    @State private var target:OwnBuildCache = .care
    @State private var cleanupPlan:BuildCachePlan?
    @State private var cleanupText="Выберите наш кеш сборки."
    @State private var cleanupBusy=false
    @State private var confirmTrash=false
    @State private var recoveryURL:URL?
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
                        Metric(title:"С запуска ОС",value:elapsedText(s.uptime),icon:"clock")
                        Metric(title:"Экономия",value:s.lowPower.map{$0 ? "Вкл":"Выкл"} ?? "—",icon:"bolt.circle").accessibilityLabel("Режим энергосбережения: "+(s.lowPower.map{$0 ? "Включён":"Выключен"} ?? "Недоступно"))
                        Text(s.updated.formatted(.dateTime.hour().minute().second())).font(.system(size:10,design:.monospaced)).accessibilityLabel("Последнее обновление, "+s.updated.formatted(.dateTime.hour().minute().second()))
                    }
                }
                Panel(title:"02 / СЕАНС"){
                    SessionPanel(readings:monitor.readings,reset:{monitor.resetReadings()})
                }
                #if os(macOS)
                Panel(title:"03 / КЕШ"){
                    DisclosureGroup("Выбрать и оценить кеш",isExpanded:$showCache){
                    VStack(alignment:.leading,spacing:8){
                        Text("Одна папка ~/Library/Caches: только объём и число файлов. Без содержимого, имён и ссылок.").font(.caption)
                        Text(previewText).font(.system(size:12,design:.monospaced))
                        Button(previewing ? "Подсчёт…":"Выбрать папку кеша…"){picking=true}.buttonStyle(CareButtonStyle()).disabled(previewing)
                        Text("Ограниченная оценка, не объём для удаления. Ничего не удаляется.").font(.caption)
                    }.padding(.top,7)
                    }.animation(reduceMotion ? nil:.easeInOut(duration:0.22),value:showCache)
                }
                Panel(title:"04 / ОСТАТКИ"){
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
                Panel(title:"05 / КОРЗИНА"){
                    DisclosureGroup("Наш кеш сборки",isExpanded:$showCleanup){
                        VStack(alignment:.leading,spacing:8){
                            Picker("Проект",selection:$target){ForEach(OwnBuildCache.allCases){item in Text(item.rawValue).tag(item)}}.disabled(cleanupBusy)
                            Text(cleanupText).font(.system(size:12,design:.monospaced))
                            Button(cleanupBusy ? "Проверка…":"Предпросмотр"){prepareCleanup()}.buttonStyle(CareButtonStyle()).disabled(cleanupBusy)
                            Button("В Корзину…",role:.destructive){confirmTrash=true}.buttonStyle(CareButtonStyle()).disabled(cleanupPlan == nil || cleanupBusy)
                            if let recoveryURL{Button("Показать в Корзине"){NSWorkspace.shared.activateFileViewerSelecting([recoveryURL])}.buttonStyle(CareButtonStyle())}
                            Text("Только наши BuildCache, после проверки. Закройте сборки. Корзина не освобождает место сразу; возврат через «Вернуть» в Finder. Чужие кеши, cookies и сессии не затрагиваются.").font(.caption)
                        }.padding(.top,7)
                    }.animation(reduceMotion ? nil:.easeInOut(duration:0.22),value:showCleanup)
                }
                Panel(title:"06 / РАБОЧЕЕ МЕСТО"){
                    DisclosureGroup("Открыть папку",isExpanded:$showWorkspace){
                        VStack(alignment:.leading,spacing:6){
                            ForEach(KnownWorkspace.allCases){workspace in
                                Button(workspace.rawValue){openWorkspace(workspace)}.buttonStyle(CareButtonStyle())
                            }
                            Text("Только открытие существующих папок. Файлы не перемещаются и не переименовываются.").font(.caption)
                        }.padding(.top,7)
                    }.animation(reduceMotion ? nil:.easeInOut(duration:0.22),value:showWorkspace)
                }
                Panel(title:"07 / ИНСТРУМЕНТЫ"){
                    DisclosureGroup("Открыть инструменты macOS",isExpanded:$showTools){
                    VStack(alignment:.leading,spacing:6){
                        Button("Мониторинг системы"){launchApp(bundle:"com.apple.ActivityMonitor")}.buttonStyle(CareButtonStyle())
                        Button("Настройки системы → Хранилище"){launchApp(bundle:"com.apple.systempreferences")}.buttonStyle(CareButtonStyle())
                        if let url=moleURL(){Button("Открыть установленный Mole"){launchURL(url)}.buttonStyle(CareButtonStyle())}
                        Text("Открываются по нажатию. Удаление приложений, cookies и сессий не выполняется.").font(.caption)
                    }.padding(.top,7)
                    }.animation(reduceMotion ? nil:.easeInOut(duration:0.22),value:showTools)
                }
                #else
                Text("На iPhone и Watch — только доступные показатели. Системной очистки нет.").font(.caption)
                #endif
                Text("Без автоочистки и передачи данных.").font(.caption)
            }.padding(13).foregroundStyle(ink)
        }.background(canvas.ignoresSafeArea()).preferredColorScheme(.light)
        .transaction{if reduceMotion{$0.animation=nil;$0.disablesAnimations=true}}
        .onAppear{monitor.start()}
        #if !os(macOS)
        .onChange(of:scenePhase){_,phase in if phase == .active {monitor.setCadence(5);monitor.sample()}else{monitor.setCadence(0)}}
        #endif
        #if os(macOS)
        .frame(minWidth:450,minHeight:520)
        .onChange(of:target){cleanupPlan=nil;cleanupText="Нужен новый предпросмотр.";recoveryURL=nil}
        .alert("Переместить выбранный кеш в Корзину?",isPresented:$confirmTrash){
            Button("Отмена",role:.cancel){}
            Button("В Корзину",role:.destructive){performCleanup()}
        }message:{
            Text(cleanupConfirmationMessage)
        }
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
    private var cleanupConfirmationMessage:String {
        let summary=cleanupPlan.map { "\(gigabytes($0.bytes)), файлов: \($0.files)." } ?? ""
        return "Только BuildCache проекта \(target.rawValue). \(summary) Проверьте, что сборки завершены. Корзина не очищается; место освободится не сразу. Данные можно вернуть в Finder."
    }
    func prepareCleanup(){
        let chosen=target
        cleanupPlan=nil;recoveryURL=nil;cleanupBusy=true;cleanupText="Проверка…"
        DispatchQueue.global(qos:.utility).async{
            let home=FileManager.default.homeDirectoryForCurrentUser
            do{
                let plan=try ownBuildCachePreview(project:try chosen.verifiedParent(home:home),home:home)
                DispatchQueue.main.async{
                    if target==chosen{
                        cleanupPlan=plan
                        cleanupText="Проверено: "+ByteCountFormatter.string(fromByteCount:plan.bytes,countStyle:.file)+", файлов: "+String(plan.files)
                    }
                    cleanupBusy=false
                }
            }catch{
                DispatchQueue.main.async{cleanupText=(error as? CleanupError)?.localizedDescription ?? "Предпросмотр недоступен. Ничего не перемещено.";cleanupBusy=false}
            }
        }
    }
    func performCleanup(){
        guard let plan=cleanupPlan,!cleanupBusy else{return}
        let chosen=target
        cleanupPlan=nil;cleanupBusy=true;cleanupText="Повторная проверка…"
        DispatchQueue.global(qos:.utility).async{
            do{
                let result=try trashOwnBuildCache(target:chosen,confirmed:plan)
                DispatchQueue.main.async{recoveryURL=result;cleanupText="Перемещено в Корзину. Чтобы вернуть, Finder → Корзина → Вернуть.";cleanupBusy=false}
            }catch{
                DispatchQueue.main.async{cleanupText=(error as? CleanupError)?.localizedDescription ?? "Не удалось переместить в Корзину. Проверьте Finder; повторная проверка обязательна.";cleanupBusy=false}
            }
        }
    }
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
    var readings=SessionReadings()
    let baseDate=Date(timeIntervalSince1970:1_000_000)
    for i in 0..<15 {var sample=StatusSnapshot();sample.updated=baseDate.addingTimeInterval(Double(i)*5);sample.cpu=Double(i);sample.battery=90-i;sample.diskFree=Int64(1000+i);readings.record(sample)}
    precondition(readings.samples.count==12 && readings.duration==55 && readings.cpuAverage==8.5 && readings.batteryChange == -11 && readings.diskChange==11)
    readings.reset();precondition(readings.samples.isEmpty && readings.cpuAverage==nil && readings.duration==nil)
    var absent=StatusSnapshot();absent.cpu=nil;absent.battery=nil;absent.diskFree=nil;readings.record(absent)
    precondition(readings.cpuAverage==nil && readings.batteryChange==nil && readings.diskChange==nil)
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
    // Synthetic compiler cache validation, stale plan detection, unknown file and link fail-closed.
    // Deliberately never call trashItem in a test.
    let testHome=base.resolvingSymlinksInPath(),project=testHome.appendingPathComponent("synthetic-project",isDirectory:true)
    let cache=project.appendingPathComponent("BuildCache",isDirectory:true)
    try! fm.createDirectory(at:cache,withIntermediateDirectories:true)
    try! Data(repeating:1,count:1024).write(to:cache.appendingPathComponent("Module.pcm"))
    let plan=try! ownBuildCachePreview(project:project,home:testHome)
    precondition(plan.files==1 && plan.entries==1 && plan.bytes>=0)
    precondition((try! revalidateOwnBuildCache(project:project,home:testHome,plan:plan)).path==cache.path)
    try! Data(repeating:2,count:2048).write(to:cache.appendingPathComponent("Another.swiftmodule"))
    do{_ = try revalidateOwnBuildCache(project:project,home:testHome,plan:plan);fatalError("stale plan allowed")}catch{}
    do{_ = try ownBuildCachePreview(project:project,home:testHome,limit:0);fatalError("incomplete preview allowed")}catch{}
    let unknown=cache.appendingPathComponent("unknown.txt");try! Data("SYNTHETIC UNKNOWN".utf8).write(to:unknown)
    do{_ = try ownBuildCachePreview(project:project,home:testHome);fatalError("unknown file allowed")}catch{}
    // Move synthetic fixture aside, not to Trash, then create a fresh cache test.
    try! fm.moveItem(at:cache,to:project.appendingPathComponent("fixture-unknown"))
    try! fm.createDirectory(at:cache,withIntermediateDirectories:true)
    try! fm.createSymbolicLink(at:cache.appendingPathComponent("Outside.pcm"),withDestinationURL:outside)
    do{_ = try ownBuildCachePreview(project:project,home:testHome);fatalError("symlink allowed")}catch{}
    try! fm.moveItem(at:cache,to:project.appendingPathComponent("fixture-link"))
    try! fm.createDirectory(at:cache,withIntermediateDirectories:true)
    let regular=cache.appendingPathComponent("Module.pcm")
    try! Data(repeating:1,count:1024).write(to:regular)
    try! fm.linkItem(at:regular,to:cache.appendingPathComponent("Hard.pcm"))
    do{_ = try ownBuildCachePreview(project:project,home:testHome);fatalError("hardlink allowed")}catch{}
    let c=CPUSampler();_ = c.read();Thread.sleep(forTimeInterval:0.25)
    let cpu=c.read();precondition(cpu.map{(0...100).contains($0)} ?? false)
    let m=Monitor();m.sample();precondition(m.snapshot.ramBytes>0 && m.snapshot.diskFree.map{$0>=0}==true)
    print("PASS — synthetic rolling-session capacity/reset/missing metrics; real public CPU sample, physical RAM, volume, thermal and battery read; synthetic cache aggregate, broad-root rejection, symlink rejection, bounded scan, synthetic leftover counts and link exclusion; own synthetic BuildCache strict validation, stale/partial/unknown/symlink/hardlink rejection. No real cache scan or Trash operation.")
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
