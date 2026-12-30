import AppKit
import SwiftUI
import Combine
import QuartzCore
import Network
import IOKit.ps
import CoreAudio
import Darwin

// Only local date and public power-source APIs. No network, input monitoring or permissions.
enum PowerFeed:Equatable {case battery,external}
struct PowerStatus:Equatable {
    let percent: Int?
    let charging: Bool
    var feed:PowerFeed? = nil
    var chargingKnown=false
    var compactText: String {
        guard let percent else { return "—%" }
        return "\(percent)%"
    }
    var explanation: String {
        guard let percent else { return "Заряд не определён" }
        return charging ? "Зарядка · \(percent)%" : (feed == .external ? "От сети · \(percent)%" : "Батарея · \(percent)%")
    }
    static func sample() -> PowerStatus {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else {
            return PowerStatus(percent: nil, charging: false)
        }
        for item in list {
            guard let description = IOPSGetPowerSourceDescription(info, item)?.takeUnretainedValue() as? [String: Any],
                  let current = description[kIOPSCurrentCapacityKey as String] as? NSNumber,
                  let maximum = description[kIOPSMaxCapacityKey as String] as? NSNumber,
                  maximum.doubleValue > 0 else { continue }
            let percent = Int((100 * current.doubleValue / maximum.doubleValue).rounded())
            guard (0...100).contains(percent) else { continue }
            if let type=description[kIOPSTypeKey as String] as? String,type != (kIOPSInternalBatteryType as String) {continue}
            let chargingValue=description[kIOPSIsChargingKey as String] as? NSNumber
            let charging=chargingValue?.boolValue ?? false
            let raw=description[kIOPSPowerSourceStateKey as String] as? String
            let feed:PowerFeed? = raw == (kIOPSACPowerValue as String) ? .external : (raw == (kIOPSBatteryPowerValue as String) ? .battery:nil)
            return PowerStatus(percent: percent, charging: charging,feed:feed,chargingKnown:chargingValue != nil)
        }
        return PowerStatus(percent: nil, charging: false)
    }
}

// Read only the current track via Music's public AppleScript dictionary.
// The user explicitly opts in each launch. No open/launch, playback controls,
// library scans, audio, artwork or remote-control private APIs.
enum MusicRepeat:String {
    case off, one, all
    var next:MusicRepeat { switch self {case .off:return .all;case .all:return .one;case .one:return .off} }
    var label:String { switch self {case .off:return "Выкл";case .one:return "1";case .all:return "Все"} }
}
struct MusicReading:Equatable {
    enum Availability:Equatable { case off, notRunning, waiting, playing, paused, stopped, denied, unavailable }
    var availability: Availability
    var name = ""
    var artist = ""
    var position: Int? = nil
    var duration: Int? = nil
    // Current-track ID stays in volatile memory only; never logged or exported.
    var trackID:String? = nil
    var shuffleEnabled:Bool? = nil
    var repeatMode:MusicRepeat? = nil
    var playing: Bool { availability == .playing && !name.isEmpty }
    var seekable:Bool {
        (availability == .playing || availability == .paused) && position != nil && (duration ?? 0)>0 && (!name.isEmpty || trackID != nil)
    }
    var label: String {
        switch availability {
        case .off: return "Музыка выключена"
        case .notRunning: return "Приложение Музыка не открыто"
        case .waiting: return "Проверка Музыки…"
        case .playing: return "Воспроизводится"
        case .paused: return "Пауза"
        case .stopped: return "Воспроизведение остановлено"
        case .denied: return "Разрешите Музыку в настройках"
        case .unavailable: return "Информация недоступна"
        }
    }
    var progress: Double? {
        guard let position, let duration, duration > 0 else { return nil }
        return max(0,min(1,Double(position)/Double(duration)))
    }
    func sameTrack(as other:MusicReading)->Bool {
        if let trackID,let second=other.trackID {return trackID==second}
        return !name.isEmpty && name==other.name && artist==other.artist && duration==other.duration
    }
    static func parse(state: String, name: String, artist: String, position: Int, duration: Int,
                      trackID:String="", shuffle:Int = -1, repeatText:String="") -> MusicReading {
        let status: Availability
        switch state.lowercased() {
        case "playing": status = .playing
        case "paused": status = .paused
        case "stopped": status = .stopped
        case "notrunning": status = .notRunning
        default: status = .unavailable
        }
        let visibleName = (status == .playing || status == .paused) ? name : ""
        let visibleArtist = (status == .playing || status == .paused) ? artist : ""
        let dur=duration > 0 && duration < Int32.max ? duration:nil
        let pos=position >= 0 ? min(position,dur ?? position):nil
        return MusicReading(availability:status,name:visibleName,artist:visibleArtist,
                            position:pos,duration:dur,trackID:(trackID.isEmpty || visibleName.isEmpty) ? nil:trackID,
                            shuffleEnabled:(shuffle == 0 ? false : shuffle == 1 ? true : nil),
                            repeatMode:MusicRepeat(rawValue:repeatText.lowercased()))
    }
    static func sample() -> MusicReading {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").isEmpty else {
            return MusicReading(availability:.notRunning)
        }
        let code = """
        if application id "com.apple.Music" is not running then return {"notrunning", "", "", -1, -1, "", -1, ""}
        tell application id "com.apple.Music"
            set stateText to (player state as text)
            set trackName to ""
            set artistName to ""
            set currentPosition to -1
            set trackLength to -1
            set trackToken to ""
            set shuffleValue to -1
            set repeatValue to ""
            try
                if shuffle enabled then
                    set shuffleValue to 1
                else
                    set shuffleValue to 0
                end if
            end try
            try
                set repeatValue to (song repeat as text)
            end try
            if stateText is "playing" or stateText is "paused" then
                try
                    set trackName to (name of current track as text)
                    set artistName to (artist of current track as text)
                    set currentPosition to (player position as integer)
                    set trackLength to (duration of current track as integer)
                end try
                try
                    set trackToken to (persistent ID of current track as text)
                end try
            end if
            return {stateText, trackName, artistName, currentPosition, trackLength, trackToken, shuffleValue, repeatValue}
        end tell
        """
        guard let script = NSAppleScript(source:code) else { return MusicReading(availability:.unavailable) }
        var error: NSDictionary?
        let descriptor = script.executeAndReturnError(&error)
        if let error {
            let code = (error["NSAppleScriptErrorNumber"] as? NSNumber)?.intValue
            if code == -1743 || code == -1744 { return MusicReading(availability:.denied) }
            return MusicReading(availability:.unavailable)
        }
        guard descriptor.numberOfItems >= 8 else { return MusicReading(availability:.unavailable) }
        return parse(state: descriptor.atIndex(1)?.stringValue ?? "",
                     name: descriptor.atIndex(2)?.stringValue ?? "",
                     artist: descriptor.atIndex(3)?.stringValue ?? "",
                     position: Int(descriptor.atIndex(4)?.int32Value ?? -1),
                     duration: Int(descriptor.atIndex(5)?.int32Value ?? -1),
                     trackID:descriptor.atIndex(6)?.stringValue ?? "",
                     shuffle:Int(descriptor.atIndex(7)?.int32Value ?? -1),
                     repeatText:descriptor.atIndex(8)?.stringValue ?? "")
    }
}
enum SeekRequest {
    case absolute(Int)
    case relative(Int)
    static func bounded(_ value:Double,duration:Int)->Int? {
        guard value.isFinite,duration>0,duration<Int32.max else{return nil}
        return Int(max(0,min(Double(duration),value)).rounded())
    }
    func scriptValue(duration:Int)->String? {
        switch self {
        case .absolute(let requested):
            guard let seconds=Self.bounded(Double(requested),duration:duration) else{return nil};return String(seconds)
        case .relative(let seconds):
            guard [-15,15].contains(seconds) else{return nil};return "(player position as real) + (\(seconds))"
        }
    }
}
enum NetworkState {
    case unknown, connected, offline
    var label: String {
        switch self {
        case .unknown: return "Сеть: проверка"
        case .connected: return "Сеть: доступна"
        case .offline: return "Сеть: нет связи"
        }
    }
    static func from(_ status: NWPath.Status) -> NetworkState {
        switch status {
        case .satisfied: return .connected
        case .unsatisfied: return .offline
        default: return .unknown
        }
    }
}

// Only the current default output device; no enumeration, address or audio capture.
struct OutputAudio:Equatable {
    let device: AudioDeviceID?
    let name: String
    let volume: Float?
    let adjustable: Bool
    var muted:Bool? = nil
    static func volumeAddress() -> AudioObjectPropertyAddress {
        AudioObjectPropertyAddress(mSelector:kAudioDevicePropertyVolumeScalar,mScope:kAudioDevicePropertyScopeOutput,mElement:kAudioObjectPropertyElementMain)
    }
    static func defaultOutput() -> AudioDeviceID? {
        var address=AudioObjectPropertyAddress(mSelector:kAudioHardwarePropertyDefaultOutputDevice,mScope:kAudioObjectPropertyScopeGlobal,mElement:kAudioObjectPropertyElementMain)
        var device=AudioDeviceID(kAudioObjectUnknown)
        var size=UInt32(MemoryLayout<AudioDeviceID>.size)
        let result=AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject),&address,0,nil,&size,&device)
        return result == noErr && device != AudioDeviceID(kAudioObjectUnknown) ? device : nil
    }
    static func sample(includeName:Bool=true,previous:OutputAudio?=nil) -> OutputAudio {
        guard let device=defaultOutput() else {
            return OutputAudio(device:nil,name:"Звуковой выход не определён",volume:nil,adjustable:false)
        }
        var nameAddress=AudioObjectPropertyAddress(mSelector:kAudioObjectPropertyName,mScope:kAudioObjectPropertyScopeGlobal,mElement:kAudioObjectPropertyElementMain)
        var ref:Unmanaged<CFString>?
        var nameSize=UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let name:String
        if includeName,let previous,previous.device==device,previous.name != "Звуковой выход" {
            name=previous.name
        } else if includeName,AudioObjectGetPropertyData(device,&nameAddress,0,nil,&nameSize,&ref)==noErr {
            name=ref?.takeRetainedValue() as String? ?? "Звуковой выход"
        } else {name="Звуковой выход"}
        var address=volumeAddress()
        var scalar:Float32=0;var size=UInt32(MemoryLayout<Float32>.size)
        var canSet:DarwinBoolean=false
        let available=AudioObjectHasProperty(device,&address) && AudioObjectGetPropertyData(device,&address,0,nil,&size,&scalar) == noErr
        let settable=available && AudioObjectIsPropertySettable(device,&address,&canSet) == noErr && canSet.boolValue
        var muteAddress=AudioObjectPropertyAddress(mSelector:kAudioDevicePropertyMute,mScope:kAudioDevicePropertyScopeOutput,mElement:kAudioObjectPropertyElementMain)
        var mute:UInt32=0;var muteSize=UInt32(MemoryLayout<UInt32>.size)
        let hasMute=AudioObjectHasProperty(device,&muteAddress) && AudioObjectGetPropertyData(device,&muteAddress,0,nil,&muteSize,&mute)==noErr
        return OutputAudio(device:device,name:name,volume:available && scalar.isFinite ? max(0,min(1,scalar)) : nil,adjustable:settable,muted:hasMute ? mute != 0:nil)
    }
    // Called only by the explicit button. Refuse if output changed since display.
    static func apply(_ value:Double,to expected:AudioDeviceID?) -> Bool {
        guard let expected, let actual=defaultOutput(), expected == actual else{return false}
        var address=volumeAddress();var canSet:DarwinBoolean=false
        guard AudioObjectHasProperty(actual,&address),AudioObjectIsPropertySettable(actual,&address,&canSet) == noErr,canSet.boolValue else{return false}
        var scalar=Float32(max(0,min(1,value)));let size=UInt32(MemoryLayout<Float32>.size)
        return AudioObjectSetPropertyData(actual,&address,0,nil,size,&scalar) == noErr
    }
    static func openSoundSettings() {
        // Public application launch, not undocumented deep-link or device switching.
        if let app=NSWorkspace.shared.urlForApplication(withBundleIdentifier:"com.apple.systempreferences") {
            NSWorkspace.shared.openApplication(at:app,configuration:NSWorkspace.OpenConfiguration(),completionHandler:nil)
        }
    }
}
enum TrackCommand:String { case previous="previous track", playPause="playpause", next="next track" }
struct MusicRemote {
    // All write operations require the direct user action in IslandState.
    // No command or arbitrary script comes from a track or external source.
    private static func execute(_ body:String)->Bool {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.Music").isEmpty else{return false}
        let source="""
        if application id "com.apple.Music" is not running then return false
        tell application id "com.apple.Music"
            \(body)
        end tell
        return true
        """
        guard let script=NSAppleScript(source:source) else{return false}
        var error:NSDictionary?
        let result=script.executeAndReturnError(&error)
        return error == nil && result.booleanValue
    }
    static func send(_ command:TrackCommand)->Bool {execute(command.rawValue)}
    static func setShuffle(_ enabled:Bool)->Bool {execute("set shuffle enabled to "+(enabled ? "true":"false"))}
    static func setRepeat(_ mode:MusicRepeat)->Bool {execute("set song repeat to "+mode.rawValue)}
    // Quote ordinary track metadata as a literal, never as executable AppleScript.
    // Reject control characters rather than making an unsafe or ambiguous command.
    static func literal(_ text:String)->String? {
        guard text.utf8.count<=1024, !text.unicodeScalars.contains(where:CharacterSet.controlCharacters.contains) else{return nil}
        return "\"" + text.replacingOccurrences(of:"\\",with:"\\\\").replacingOccurrences(of:"\"",with:"\\\"") + "\""
    }
    static func seekBody(_ request:SeekRequest, expected:MusicReading)->String? {
        guard expected.seekable,let duration=expected.duration,let value=request.scriptValue(duration:duration) else{return nil}
        let identityCheck:String
        if let id=expected.trackID, !id.isEmpty, id.count<=128,
           id.unicodeScalars.allSatisfy({CharacterSet(charactersIn:"0123456789ABCDEFabcdef").contains($0)}),
           let quoted=literal(id) {
            identityCheck="if (persistent ID of current track as text) is not "+quoted+" then return false"
        } else {
            guard !expected.name.isEmpty,let title=literal(expected.name),let artist=literal(expected.artist) else{return nil}
            identityCheck="if (name of current track as text) is not "+title+" then return false\nif (artist of current track as text) is not "+artist+" then return false"
        }
        return """
        try
            if player state is not playing and player state is not paused then return false
            \(identityCheck)
            set actualLength to (duration of current track as real)
            if actualLength <= 0 then return false
            if actualLength < \(duration-2) or actualLength > \(duration+2) then return false
            set requestedPosition to \(value)
            if requestedPosition < 0 then set requestedPosition to 0
            if requestedPosition > actualLength then set requestedPosition to actualLength
            set player position to requestedPosition
        on error
            return false
        end try
        """
    }
    static func seek(_ request:SeekRequest,expected:MusicReading)->Bool {
        guard let body=seekBody(request,expected:expected) else{return false}
        return execute(body)
    }
}

// Aggregate public Mach host CPU counters; no per-process sampling or sudo.
struct HostCPUTicks:Equatable {
    let user:UInt32
    let system:UInt32
    let idle:UInt32
    let nice:UInt32
    static func sample()->HostCPUTicks? {
        let host=mach_host_self()
        defer{mach_port_deallocate(mach_task_self_,host)}
        var info=host_cpu_load_info_data_t()
        var count=mach_msg_type_number_t(MemoryLayout<host_cpu_load_info_data_t>.size/MemoryLayout<integer_t>.size)
        let result=withUnsafeMutablePointer(to:&info){ptr in
            ptr.withMemoryRebound(to:integer_t.self,capacity:Int(count)){host_statistics(host,HOST_CPU_LOAD_INFO,$0,&count)}
        }
        guard result==KERN_SUCCESS else{return nil}
        return HostCPUTicks(user:info.cpu_ticks.0,system:info.cpu_ticks.1,idle:info.cpu_ticks.2,nice:info.cpu_ticks.3)
    }
    static func percent(from a:HostCPUTicks,to b:HostCPUTicks)->Int? {
        let busy=UInt64(b.user &- a.user)+UInt64(b.system &- a.system)+UInt64(b.nice &- a.nice)
        let idle=UInt64(b.idle &- a.idle)
        let total=busy+idle
        guard total>0,total<1_000_000_000 else{return nil}
        return Int((100*Double(busy)/Double(total)).rounded())
    }
}
enum ThermalLabel {
    static func text(_ state:ProcessInfo.ThermalState)->String {
        switch state {
        case .nominal:return "Норма"
        case .fair:return "Повышенное"
        case .serious:return "Высокое"
        case .critical:return "Критическое"
        @unknown default:return "Недоступно"
        }
    }
}
struct OptimizationMetrics {
    let loadOne:Double?
    let cores:Int
    let physicalMemory:UInt64
    let availableBytes:Int64?
    static func sample()->OptimizationMetrics {
        var load=[Double](repeating:0,count:3)
        let count=getloadavg(&load,3)
        let free=(try? URL(fileURLWithPath:"/").resourceValues(forKeys:[.volumeAvailableCapacityForImportantUsageKey]))?.volumeAvailableCapacityForImportantUsage
        return OptimizationMetrics(loadOne:count > 0 ? load[0]:nil,cores:max(1,ProcessInfo.processInfo.activeProcessorCount),physicalMemory:ProcessInfo.processInfo.physicalMemory,availableBytes:free)
    }
    var loadLabel:String { guard let loadOne else{return "Недоступно"};return String(format:"%.2f",loadOne)+" / "+String(cores)+" лог. ядер" }
    var memoryLabel:String {ByteCountFormatter.string(fromByteCount:Int64(clamping:physicalMemory),countStyle:.memory)}
    var storageLabel:String {guard let availableBytes else{return "Недоступно"};return ByteCountFormatter.string(fromByteCount:availableBytes,countStyle:.file)}
    static func open(_ bundle:String) {
        if let app=NSWorkspace.shared.urlForApplication(withBundleIdentifier:bundle) {
            NSWorkspace.shared.openApplication(at:app,configuration:NSWorkspace.OpenConfiguration(),completionHandler:nil)
        }
    }
}

struct IslandSignal:Equatable {
    let key:String
    let icon:String
    let value:String?
    let text:String
}
struct DisplayReading:Equatable {
    let count:Int
    let sizes:[String]
    static func sample()->DisplayReading {
        let screens=NSScreen.screens
        // Aggregate dimensions only, no display IDs, names, or screen capture.
        return DisplayReading(count:screens.count,sizes:screens.map {
            "\(Int($0.frame.width.rounded()))x\(Int($0.frame.height.rounded()))@\($0.backingScaleFactor)"
        }.sorted())
    }
}
enum LocalEventDetector {
    static func audio(_ old:OutputAudio,_ next:OutputAudio)->IslandSignal? {
        guard let a=old.device,let b=next.device else{return nil}
        if a != b {return IslandSignal(key:"route",icon:"speaker.wave.2",value:nil,text:"Звуковой выход изменён")}
        if let m=old.muted,let n=next.muted,m != n {
            return IslandSignal(key:"sound",icon:n ? "speaker.slash.fill":"speaker.wave.2.fill",value:nil,text:n ? "Звук выключен":"Звук включён")
        }
        if let o=old.volume,let n=next.volume,o.isFinite,n.isFinite {
            let from=Int((max(0,min(1,o))*100).rounded()),to=Int((max(0,min(1,n))*100).rounded())
            guard from != to else{return nil}
            return IslandSignal(key:"sound",icon:next.muted == true ? "speaker.slash.fill":"speaker.wave.2.fill",value:"\(to)%",text:"Громкость · \(to)%")
        }
        return nil
    }
    static func power(_ old:PowerStatus,_ next:PowerStatus)->IslandSignal? {
        let value=next.percent.map{"\($0)%"}
        if let a=old.feed,let b=next.feed,a != b {
            return IslandSignal(key:"power",icon:b == .external ? "bolt.fill":"battery.75percent",value:value,text:b == .external ? "Питание подключено":"Питание от батареи")
        }
        if old.chargingKnown,next.chargingKnown,old.percent != nil,next.percent != nil,old.feed == next.feed,old.charging != next.charging {
            return IslandSignal(key:"power",icon:next.charging ? "bolt.fill":"battery.100percent",value:value,text:next.charging ? "Зарядка началась":"Зарядка приостановлена")
        }
        return nil
    }
    static func network(_ old:NetworkState,_ next:NetworkState)->IslandSignal? {
        guard old != .unknown,next != .unknown,old != next else{return nil}
        return IslandSignal(key:"network",icon:next == .connected ? "wifi":"wifi.slash",value:nil,text:next.label)
    }
    static func display(_ old:DisplayReading,_ next:DisplayReading)->IslandSignal? {
        guard old.count>0,next.count>0,old != next else{return nil}
        let text=next.count>old.count ? "Дисплей подключён" : (next.count<old.count ? "Дисплей отключён":"Размер экрана изменён")
        return IslandSignal(key:"display",icon:"display",value:"\(next.count)",text:text+" · \(next.count)")
    }
}
struct LocalIslandEvent: Identifiable { let id=UUID(); let when:Date; let text:String;let key:String }
enum LiveActivity { case event,timer,music,idle }
enum HoverPolicy {
    static func inside(signal:Bool,actual:Bool?)->Bool {actual ?? signal}
    static func mayCollapse(pinned:Bool,seeking:Bool,inside:Bool)->Bool {!pinned && !seeking && !inside}
    static func mayExpand(inside:Bool,suppressed:Bool)->Bool {inside && !suppressed}
}
enum QuickAction {case work,health,studio,monitor,systemCare}
enum QuickAppLocation {
    static func root(documents: URL?, islandBundle: URL) -> URL? {
        let folder=islandBundle.deletingLastPathComponent()
        if folder.lastPathComponent=="island" {return folder.deletingLastPathComponent()}
        return documents?.appendingPathComponent("Macintosh Setup",isDirectory:true)
    }
    static func destination(_ target:QuickAction,documents: URL?,islandBundle:URL)->(URL,String)? {
        guard let base=root(documents:documents,islandBundle:islandBundle) else{return nil}
        switch target {
        case .work:return (base.appendingPathComponent("workspace-panel/Macintosh Workspace Panel.app"),"local.macintosh.workspace-panel")
        case .health:return (base.appendingPathComponent("health/Macintosh Health.app"),"local.macintosh.health.publicjournal")
        case .studio:return (base.appendingPathComponent("studio/Macintosh Studio Native.app"),"local.pixelstudio.public")
        case .systemCare:return (base.appendingPathComponent("system-care/Macintosh System Care.app"),"local.macintosh.systemcare.public")
        default:return nil
        }
    }
}
final class IslandState: ObservableObject {
    @Published var now = Date()
    @Published var battery = PowerStatus.sample()
    @Published private(set) var cpuPercent:Int?=nil
    @Published private(set) var thermalState=ProcessInfo.processInfo.thermalState
    private var lastCPUTicks:HostCPUTicks?
    @Published var expanded = false
    @Published var notchAttached=false
    @Published var sideClock = false {
        didSet { preferences?.set(sideClock, forKey: "showSideClock") }
    }
    @Published var menuClockStatus="Часы в меню: ожидание"
    @Published var menuClock = false {
        didSet { preferences?.set(menuClock, forKey:"showPixelMenuClock") }
    }
    @Published var allSpaces = true {
        didSet { preferences?.set(allSpaces, forKey: "showAllSpaces") }
    }
    private let preferences: UserDefaults?
    @Published var pinned = false
    @Published var focusDeadline: Date?
    @Published var showOptimization=false {
        didSet { if showOptimization { showHistory=false;metrics=OptimizationMetrics.sample();lastMetrics=Date() } }
    }
    @Published var showHistory=false { didSet {if showHistory {showOptimization=false}} }
    @Published private(set) var history:[LocalIslandEvent]=[]
    @Published var metrics:OptimizationMetrics? = nil
    private var lastMetrics=Date.distantPast
    @Published var eventText=""
    @Published var eventIcon="sparkle"
    @Published var eventValue:String?=nil
    @Published var eventPulse=false
    private var eventToken=0
    private var pulseToken=0
    private var visibleEventKey:String?=nil
    private var lastKnownNetwork:NetworkState?=nil
    private var displayReading:DisplayReading?=nil
    private var lastAudioSample=Date.distantPast
    private var volumeDirty=false
    @Published var output=OutputAudio(device:nil,name:"Звуковой выход",volume:nil,adjustable:false)
    @Published var volumeDraft:Double=0.5
    @Published var network: NetworkState = .unknown
    @Published var music = MusicReading(availability:.off)
    @Published var seekDraft:Double=0
    @Published private(set) var seeking=false
    @Published private(set) var commandPending=false
    private var seekSnapshot:MusicReading?
    private var musicObservedAt=Date()
    @Published private(set) var rhythmEnabled=false
    @Published private(set) var rhythmOn=false
    // High-frequency energy presentation has its own observation channel.
    // The clock, calendar, compact capsule and side clock don't redraw for every audio tick.
    let rhythmVisual=RhythmVisualModel()
    @Published private(set) var rhythmSignal=false
    @Published private(set) var rhythmStatus="Выключено"
    private var rhythmController:Any?
    private var rhythmScalar:RhythmScalar?
    private var rhythmTimer:Timer?
    private var rhythmGeneration=0
    private var rhythmConsentRemembered=false
    @Published var showMusic = false {
        didSet {
            musicGeneration += 1
            musicDenied = false
            lastMusicSample = .distantPast
            if showMusic { music = MusicReading(availability:.waiting); refreshMusic() }
            else { music = MusicReading(availability:.off); cancelSeek(); stopRhythm() }
        }
    }
    private var musicGeneration = 0
    private var musicDenied = false
    private var musicQuerying = false
    private var lastMusicSample = Date.distantPast
    private let musicQueue = DispatchQueue(label:"local.macintosh.island.music",qos:.utility)
    private var pathMonitor: NWPathMonitor?
    private var expandWork: DispatchWorkItem?
    private var hovering = false
    private var hoverPoll:Timer?
    private var suppressHoverUntilExit=false
    var pointerInside: (() -> Bool)?
    private var timer: Timer?
    private var collapseWork: DispatchWorkItem?
    private var lastPowerSample = Date()
    var quit: () -> Void = {}
    
    init(startClock: Bool = true, preferences: UserDefaults? = .standard) {
        self.preferences = preferences
        self.sideClock = preferences?.object(forKey: "showSideClock") as? Bool ?? false
        self.allSpaces = preferences?.object(forKey: "showAllSpaces") as? Bool ?? true
        self.menuClock = preferences?.object(forKey: "showPixelMenuClock") as? Bool ?? false
        // Restore only a preference saved after explicit enable AND actual signal.
        self.rhythmConsentRemembered=preferences?.bool(forKey:"autoMusicRhythmConsent") ?? false
        if rhythmConsentRemembered {
            self.rhythmEnabled=true
            self.showMusic=true
            self.music=MusicReading(availability:.waiting)
            self.rhythmStatus="Авто · ожидание Музыки"
        }
        if startClock {
            lastCPUTicks=HostCPUTicks.sample()
            let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
                guard let self else { return }
                let oldFocus=self.focusRunning
                self.now = Date()
                if oldFocus && !self.focusRunning {self.signal("Таймер завершён",key:"timer",icon:"timer",value:"00:00")}
                if self.now.timeIntervalSince(self.lastAudioSample)>=1 {
                    self.lastAudioSample=self.now
                    self.observeAudio(OutputAudio.sample(includeName:self.showMusic,previous:self.output))
                }
                if self.rhythmEnabled {self.checkRhythm()}
                if self.expanded && self.showOptimization && self.now.timeIntervalSince(self.lastMetrics)>=10 {self.lastMetrics=self.now;self.metrics=OptimizationMetrics.sample()}
                if self.showMusic && self.now.timeIntervalSince(self.lastMusicSample) >= ((self.expanded || self.rhythmEnabled) ? 2 : 4) {
                    self.refreshMusic()
                }
                if self.now.timeIntervalSince(self.lastPowerSample) >= 5 {
                    self.lastPowerSample = self.now
                    let next=PowerStatus.sample()
                    if let event=LocalEventDetector.power(self.battery,next){self.signal(event)}
                    if self.battery != next {self.battery=next}
                    self.sampleCompactMetrics()
                }
            }
            RunLoop.main.add(t, forMode: .common)
            timer = t
            let monitor = NWPathMonitor()
            monitor.pathUpdateHandler = { [weak self] path in
                let state = NetworkState.from(path.status)
                DispatchQueue.main.async {
                    guard let self else{return}
                    if state != .unknown {
                        if let previous=self.lastKnownNetwork,let event=LocalEventDetector.network(previous,state){self.signal(event)}
                        self.lastKnownNetwork=state
                    }
                    if self.network != state {self.network=state}
                }
            }
            monitor.start(queue:DispatchQueue(label:"local.macintosh.island.network-status"))
            pathMonitor = monitor
        }
    }
    deinit { timer?.invalidate(); hoverPoll?.invalidate(); expandWork?.cancel(); collapseWork?.cancel(); pathMonitor?.cancel(); rhythmTimer?.invalidate() }
    func setRhythm(_ on:Bool) {
        if !on {stopRhythm();return}
        guard showMusic else{rhythmStatus="Сначала включите показ музыки";return}
        guard #available(macOS 14.2,*) else{rhythmStatus="Требуется macOS 14.2+";return}
        rhythmEnabled=true;rhythmStatus="Ожидание воспроизведения"
        checkRhythm()
    }
    private func startRhythm(){
        guard rhythmEnabled,showMusic,music.playing,!rhythmOn else{return}
        guard #available(macOS 14.2,*) else{return}
        let coordinator=(rhythmController as? MusicRhythmCoordinator) ?? MusicRhythmCoordinator()
        rhythmController=coordinator
        rhythmGeneration+=1;let generation=rhythmGeneration
        rhythmOn=true;rhythmStatus="Ожидание системного разрешения"
        coordinator.request(true){[weak self] success,scalar in
            guard let self,self.rhythmOn,self.rhythmGeneration==generation else{return}
            guard success,let scalar else{self.stopRhythm();self.rhythmStatus="Нет доступа или формат недоступен";return}
            self.rhythmScalar=scalar;self.rhythmStatus="Нет сигнала"
            self.rhythmTimer?.invalidate()
            let t=Timer(timeInterval:0.1,repeats:true){[weak self] _ in
                guard let self,self.rhythmOn else{return}
                let pair=scalar.snapshot(now:CACurrentMediaTime())
                self.rhythmVisual.update(level:pair.0,signal:pair.1)
                if self.rhythmSignal != pair.1 {self.rhythmSignal=pair.1}
                let status=pair.1 ? "Реакция на энергию сигнала" : "Нет сигнала"
                if status != self.rhythmStatus {self.rhythmStatus=status}
                if pair.1,!self.rhythmConsentRemembered {
                    self.rhythmConsentRemembered=true
                    self.preferences?.set(true,forKey:"autoMusicRhythmConsent")
                }
            }
            RunLoop.main.add(t,forMode:.common);self.rhythmTimer=t
        }
    }
    func stopRhythm(){
        rhythmEnabled=false
        rhythmConsentRemembered=false
        preferences?.set(false,forKey:"autoMusicRhythmConsent")
        suspendRhythm()
        rhythmStatus="Выключено"
    }
    func pauseRhythmForQuit(){
        suspendRhythm()
    }
    private func suspendRhythm(){
        rhythmGeneration+=1;rhythmOn=false;rhythmVisual.clear();rhythmSignal=false
        rhythmTimer?.invalidate();rhythmTimer=nil;rhythmScalar=nil
        if #available(macOS 14.2,*),let coordinator=rhythmController as? MusicRhythmCoordinator {coordinator.request(false){_,_ in}}
    }
    private func checkRhythm(){
        guard rhythmEnabled else{return}
        // Pause/exit does not revoke the explicitly armed option; no audio lease
        // exists while Music is idle or closed. Denial or error clears consent.
        let sourceAvailable=showMusic && music.availability != .denied && music.availability != .unavailable && music.availability != .off
        switch RhythmActivationPolicy.action(enabled:rhythmEnabled,sourceAvailable:sourceAvailable,playing:music.playing,active:rhythmOn) {
        case .disable:
            stopRhythm();rhythmStatus="Музыка недоступна";return
        case .suspend:
            suspendRhythm();rhythmStatus="Ожидание воспроизведения";return
        case .start:
            startRhythm();return
        case .idle:return
        case .validate:
            if rhythmScalar != nil,#available(macOS 14.2,*),let coordinator=rhythmController as? MusicRhythmCoordinator {
                let generation=rhythmGeneration
                coordinator.validate{[weak self] _ in
                    guard let self,self.rhythmGeneration==generation else{return}
                    self.suspendRhythm()
                    self.music=MusicReading(availability:.notRunning)
                    self.rhythmStatus="Авто · ожидание Музыки"
                }
            }
        }
    }
    func signal(_ text:String,key:String="generic",icon:String="sparkle",value:String?=nil) {
        signal(IslandSignal(key:key,icon:icon,value:value,text:text))
    }
    func signal(_ event:IslandSignal) {
        let now=Date()
        if let first=history.first,first.key==event.key,now.timeIntervalSince(first.when)<2 {
            history[0]=LocalIslandEvent(when:now,text:event.text,key:event.key)
        } else {
            history.insert(LocalIslandEvent(when:now,text:event.text,key:event.key),at:0)
            if history.count>8 {history.removeLast(history.count-8)}
        }
        let shouldPulse=eventText.isEmpty || visibleEventKey != event.key
        eventToken+=1;let token=eventToken
        visibleEventKey=event.key;eventText=event.text;eventIcon=event.icon;eventValue=event.value
        if shouldPulse && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            pulseToken+=1;let pulse=pulseToken
            eventPulse=true
            DispatchQueue.main.asyncAfter(deadline:.now()+0.55){[weak self] in if self?.pulseToken==pulse {self?.eventPulse=false}}
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+3){[weak self] in
            if self?.eventToken==token{self?.eventText="";self?.eventValue=nil;self?.visibleEventKey=nil}
        }
    }
    func sampleCompactMetrics(){
        let next=HostCPUTicks.sample()
        let value=lastCPUTicks.flatMap{prior in next.flatMap{HostCPUTicks.percent(from:prior,to:$0)}}
        lastCPUTicks=next
        if cpuPercent != value {cpuPercent=value}
        let thermal=ProcessInfo.processInfo.thermalState
        if thermalState != thermal {thermalState=thermal}
    }
    func openMusicControls(){
        cancelExpansion();cancelCollapse();stopHoverPoll();suppressHoverUntilExit=false
        showHistory=false;showOptimization=false
        pinned=true;expanded=true
    }
    func observeAudio(_ next:OutputAudio){
        if let event=LocalEventDetector.audio(output,next){signal(event)}
        if output.device != next.device {volumeDirty=false}
        if !volumeDirty,let volume=next.volume,volumeDraft != Double(volume) {volumeDraft=Double(volume)}
        if output != next {output=next}
    }
    func stageVolume(_ value:Double){volumeDraft=value;volumeDirty=true}
    func observeDisplay(_ next:DisplayReading){
        if let prior=displayReading,let event=LocalEventDetector.display(prior,next){signal(event)}
        displayReading=next
    }
    func refreshMusic() {
        guard showMusic else {return}
        lastMusicSample=Date()
        // Default audio status already has an independent 1 Hz observer.
        guard !musicDenied, !musicQuerying, !commandPending else{return}
        guard !NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.Music").isEmpty else {
            if music.availability != .notRunning {music = MusicReading(availability:.notRunning)}
            if seeking {cancelSeek()}
            return
        }
        musicQuerying = true
        let generation = musicGeneration
        musicQueue.async { [weak self] in
            let result = MusicReading.sample()
            DispatchQueue.main.async {
                guard let self else { return }
                self.musicQuerying = false
                guard self.showMusic && self.musicGeneration == generation else { return }
                self.musicDenied = result.availability == .denied
                if self.music.availability != .waiting && (result.availability != self.music.availability || result.name != self.music.name) {self.signal(result.playing ? "Музыка воспроизводится" : result.label,key:"music",icon:result.playing ? "music.note":"pause.fill")}
                if self.seeking,let snapshot=self.seekSnapshot,!snapshot.sameTrack(as:result) {self.cancelSeek();self.signal("Трек изменился: перемотка отменена")}
                if self.music != result {self.music=result}
                self.musicObservedAt=Date()
            }
        }
    }

    // Projection from the latest public Music position, bounded to 5s
    // and corrected at the next poll. Pause never advances locally.
    var currentMusicPosition:Double {
        guard let pos=music.position,let duration=music.duration else{return 0}
        let elapsed=music.playing ? max(0,min(5,now.timeIntervalSince(musicObservedAt))) : 0
        return max(0,min(Double(duration),Double(pos)+elapsed))
    }
    var seekValue:Double {seeking ? seekDraft:currentMusicPosition}
    var seekEnabled:Bool {showMusic && music.seekable && !commandPending}
    static func formatMediaTime(_ value:Double)->String {
        guard value.isFinite else{return "—"}
        let n=Int(max(0,min(Double(Int32.max-1),value.rounded(.down))))
        if n>=3600 {return String(format:"%d:%02d:%02d",n/3600,(n/60)%60,n%60)}
        return String(format:"%d:%02d",n/60,n%60)
    }
    func beginSeek() {
        guard seekEnabled,!seeking else{return}
        seekSnapshot=music;seekDraft=currentMusicPosition;seeking=true
    }
    func stageSeek(_ value:Double) {
        if !seeking {beginSeek()}
        guard seeking,let duration=seekSnapshot?.duration,let clamped=SeekRequest.bounded(value,duration:duration) else{return}
        seekDraft=Double(clamped)
    }
    func cancelSeek() {seeking=false;seekSnapshot=nil}
    func commitSeek() {
        guard seeking,let expected=seekSnapshot,expected.sameTrack(as:music),let duration=expected.duration,
              let seconds=SeekRequest.bounded(seekDraft,duration:duration) else {cancelSeek();return}
        cancelSeek()
        performMusicWrite("Перемотка",operation:{MusicRemote.seek(.absolute(seconds),expected:expected)})
        if !hovering && !pinned {hover(false)}
    }
    func seekRelative(_ offset:Int) {
        guard seekEnabled,[-15,15].contains(offset) else{return}
        let expected=music
        cancelSeek()
        performMusicWrite("Перемотка",operation:{MusicRemote.seek(.relative(offset),expected:expected)})
    }
    func controlMusic(_ command:TrackCommand) {performMusicWrite("Команда Музыке",operation:{MusicRemote.send(command)})}
    func toggleShuffle() {
        guard let enabled=music.shuffleEnabled else{return}
        performMusicWrite("Порядок треков",operation:{MusicRemote.setShuffle(!enabled)})
    }
    func cycleRepeat() {
        guard let mode=music.repeatMode else{return}
        performMusicWrite("Режим повтора",operation:{MusicRemote.setRepeat(mode.next)})
    }
    private func performMusicWrite(_ label:String, operation:@escaping ()->Bool) {
        guard showMusic && !musicDenied else{return}
        guard !commandPending else{signal("Подождите завершения команды");return}
        // Serial queue: an in-flight metadata read cannot silently swallow a click.
        commandPending=true
        let generation=musicGeneration
        musicQueue.async { [weak self] in
            let ok=operation()
            DispatchQueue.main.async {
                guard let self else{return};self.commandPending=false
                guard self.showMusic && self.musicGeneration==generation else{return}
                self.signal(ok ? label+": готово" : label+": недоступно или трек сменился")
                self.refreshMusic()
            }
        }
    }
    func applyVolume() {
        guard showMusic,output.adjustable else{return}
        let applied=OutputAudio.apply(volumeDraft,to:output.device)
        volumeDirty=false
        let current=OutputAudio.sample(previous:output)
        observeAudio(current)
        if !applied {signal("Выход изменился или недоступен",key:"route",icon:"speaker.slash")}
    }
    // Shared formatters used on the main run loop, avoiding allocation on redraw.
    private static func makeFormatter(_ pattern:String)->DateFormatter {
        let f=DateFormatter()
        f.locale=Locale(identifier:"ru_RU");f.timeZone = .autoupdatingCurrent
        f.dateFormat=pattern
        return f
    }
    private static let clockFormatter=makeFormatter("HH:mm")
    private static let secondFormatter=makeFormatter("HH:mm:ss")
    private static let dayFormatter=makeFormatter("EEEE, d MMMM")
    private static let shortFormatter=makeFormatter("d MMM")
    private static let compactDateFormatter=makeFormatter("dd.MM")
    private var cachedDay:Date?
    private var cachedWeek:[Date]=[]
    func time(seconds: Bool = false) -> String {(seconds ? Self.secondFormatter:Self.clockFormatter).string(from:now)}
    func dateLabel() -> String {Self.dayFormatter.string(from:now)}
    func shortDate() -> String {Self.shortFormatter.string(from:now)}
    func compactDate() -> String {Self.compactDateFormatter.string(from:now)}
    private func pointerIsInside()->Bool {HoverPolicy.inside(signal:hovering,actual:pointerInside?())}
    private func cancelCollapse(){collapseWork?.cancel();collapseWork=nil}
    private func cancelExpansion(){expandWork?.cancel();expandWork=nil}
    private func stopHoverPoll(){hoverPoll?.invalidate();hoverPoll=nil}
    private func startHoverPoll(){
        guard pointerInside != nil,hoverPoll==nil else{return}
        let t=Timer(timeInterval:0.20,repeats:true){[weak self] _ in self?.checkHover()}
        RunLoop.main.add(t,forMode:.common);hoverPoll=t
    }
    private func checkHover(){
        let inside=pointerIsInside()
        if suppressHoverUntilExit {
            if !inside {suppressHoverUntilExit=false;hovering=false;stopHoverPoll()}
            return
        }
        guard expanded,!pinned else{stopHoverPoll();return}
        if inside || seeking {cancelCollapse()} else {scheduleCollapse()}
    }
    private func scheduleCollapse(){
        guard expanded,!pinned,!seeking,collapseWork==nil else{return}
        let work=DispatchWorkItem{[weak self] in
            guard let self else{return}
            self.collapseWork=nil
            guard HoverPolicy.mayCollapse(pinned:self.pinned,seeking:self.seeking,inside:self.pointerIsInside()) else{return}
            self.expanded=false;self.hovering=false;self.stopHoverPoll()
        }
        collapseWork=work
        DispatchQueue.main.asyncAfter(deadline:.now()+0.38,execute:work)
    }
    func hover(_ inside:Bool) {
        hovering=inside
        // Animated SwiftUI hit regions can emit a spurious exit; use the actual
        // pointer against this app's own current/target frame before collapsing.
        if suppressHoverUntilExit {
            if !pointerIsInside(){suppressHoverUntilExit=false;stopHoverPoll()}
            else{startHoverPoll()}
            return
        }
        if inside || pointerIsInside() {
            cancelCollapse()
            if !expanded,expandWork==nil {
                let work=DispatchWorkItem{[weak self] in
                    guard let self else{return}
                    self.expandWork=nil
                    guard HoverPolicy.mayExpand(inside:self.pointerIsInside(),suppressed:self.suppressHoverUntilExit) else{return}
                    self.expanded=true;self.startHoverPoll()
                }
                expandWork=work
                DispatchQueue.main.asyncAfter(deadline:.now()+0.12,execute:work)
            } else if expanded && !pinned {startHoverPoll()}
        } else {
            cancelExpansion()
            if expanded && !pinned {scheduleCollapse();startHoverPoll()}
        }
    }
    func togglePin(){
        cancelExpansion();cancelCollapse();suppressHoverUntilExit=false
        pinned.toggle()
        expanded=pinned || pointerIsInside()
        if expanded && !pinned {startHoverPoll()} else {stopHoverPoll()}
    }
    func collapse(){
        cancelExpansion();cancelCollapse()
        let inside=pointerIsInside()
        hovering=false;pinned=false;expanded=false
        suppressHoverUntilExit=inside
        if inside {startHoverPoll()} else {stopHoverPoll()}
    }
    var focusSeconds: Int {
        guard let focusDeadline else { return 300 }
        return max(0, Int(ceil(focusDeadline.timeIntervalSince(now))))
    }
    var focusRunning: Bool { focusDeadline != nil && focusSeconds > 0 }
    var focusProgress: Double { Double(300-focusSeconds)/300 }
    var focusText: String { String(format:"%02d:%02d", focusSeconds/60, focusSeconds%60) }
    func toggleFocus() {
        now = Date()
        if focusRunning { focusDeadline = nil;signal("Таймер остановлен",key:"timer",icon:"timer") }
        else { focusDeadline = now.addingTimeInterval(300);signal("Таймер запущен",key:"timer",icon:"timer",value:"05:00") }
    }
    var liveActivity:LiveActivity {
        if !eventText.isEmpty {return .event}
        if focusRunning {return .timer}
        if music.playing {return .music}
        return .idle
    }
    var liveProgress:Double? {
        switch liveActivity {
        case .timer:return max(0,min(1,focusProgress))
        case .music:guard let duration=music.duration,duration>0 else{return nil};return min(1,currentMusicPosition/Double(duration))
        default:return nil
        }
    }
    var activityLabel:String {
        switch liveActivity {
        case .event:return eventText
        case .timer:return focusText
        case .music:return music.name
        case .idle:return time()
        }
    }
    var activityIcon:String {
        switch liveActivity {
        case .event:return eventIcon
        case .timer:return "timer"
        case .music:return "music.note"
        case .idle:return "clock"
        }
    }
    func openQuick(_ target:QuickAction) {
        if target == .monitor {OptimizationMetrics.open("com.apple.ActivityMonitor");return}
        let fm=FileManager.default
        let documents=fm.urls(for:.documentDirectory,in:.userDomainMask).first
        guard let (url,identifier)=QuickAppLocation.destination(target,documents:documents,islandBundle:Bundle.main.bundleURL),
              fm.fileExists(atPath:url.path),Bundle(url:url)?.bundleIdentifier==identifier else{signal("Программа не найдена");return}
        NSWorkspace.shared.openApplication(at:url,configuration:NSWorkspace.OpenConfiguration(),completionHandler:nil)
    }
    func week() -> [Date] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        if cachedDay==today,!cachedWeek.isEmpty{return cachedWeek}
        let mondayOffset = (cal.component(.weekday, from: today)+5)%7
        guard let monday = cal.date(byAdding: .day, value: -mondayOffset, to: today) else { return [today] }
        cachedDay=today
        cachedWeek=(0..<7).compactMap {cal.date(byAdding:.day,value:$0,to:monday)}
        return cachedWeek
    }
}

private let graphite = Color(red: 0.10, green: 0.105, blue: 0.11)
private let ash = Color(red: 0.72, green: 0.73, blue: 0.73)
private let silver = Color(red: 0.91, green: 0.92, blue: 0.92)

struct PixelFace: View {
    private let bitmap = [
        "...............",
        "..###########..",
        "..#.........#..",
        "..#.#######.#..",
        "..#.#.#.#.#.#..",
        "..#.#..#..#.#..",
        "..#.#.#.#.#.#..",
        "..#.#.....#.#..",
        "..#.#######.#..",
        "..#.........#..",
        "..#......##.#..",
        "..###########..",
        "....#######....",
        "..............."
    ]
    var body: some View {
        Canvas { context, size in
            let cell = min(size.width/15, size.height/14)
            let x0 = (size.width-15*cell)/2, y0 = (size.height-14*cell)/2
            for (row,line) in bitmap.enumerated() {
                for (col,pixel) in line.enumerated() where pixel == "#" {
                    context.fill(Path(CGRect(x:x0+CGFloat(col)*cell, y:y0+CGFloat(row)*cell, width:cell, height:cell)), with: .color(silver))
                }
            }
        }.accessibilityHidden(true)
    }
}
struct TinyBattery: View {
    var power: PowerStatus
    var body: some View {
        HStack(spacing: 5) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 2).stroke(ash, lineWidth: 1).frame(width: 19, height: 10)
                if let p = power.percent {
                    Rectangle().fill(silver).frame(width: 15 * CGFloat(p)/100, height: 6).padding(.leading, 2)
                }
                if power.charging { Image(systemName: "bolt.fill").font(.system(size: 7)).foregroundStyle(graphite).frame(width: 19) }
            }
            Text(power.compactText).font(.system(size: 10, weight: .semibold, design: .monospaced)).foregroundStyle(ash)
        }.accessibilityLabel(power.explanation)
    }
}
struct CompactCPU:View {
    let percent:Int?
    let thermal:ProcessInfo.ThermalState
    var showThermal:Bool=true
    var body:some View {
        HStack(spacing:3) {
            Image(systemName:"cpu").font(.system(size:10,weight:.medium))
            Text(percent.map{"\($0)%"} ?? "—%").font(.system(size:10,weight:.semibold,design:.monospaced)).monospacedDigit()
            if showThermal {
                Image(systemName:"thermometer.medium").font(.system(size:9,weight:.medium))
                    .opacity(thermal == .nominal ? 0.48:1)
                    .help("Тепловое состояние: "+ThermalLabel.text(thermal)+" · не обороты вентилятора")
                    .accessibilityLabel("Тепловое состояние: "+ThermalLabel.text(thermal))
            }
        }.foregroundStyle(ash).fixedSize(horizontal:true,vertical:false)
         .help("Средняя загрузка CPU за последние ~5 секунд; тепловое состояние системы, не RPM")
         .accessibilityLabel("CPU "+(percent.map{"\($0)%"} ?? "не определено")+", тепловое состояние "+ThermalLabel.text(thermal))
    }
}
enum CompactHeaderGeometry {
    static func lanes(width:CGFloat)->(wing:CGFloat,center:CGFloat) {
        let w=max(0,width)
        let center=min(w,min(96,max(82,w*0.42)))
        return ((w-center)/2,center)
    }
}
struct CompactIslandHeader:View {
    @ObservedObject var state:IslandState
    var body:some View {
        GeometryReader { proxy in
            let lanes=CompactHeaderGeometry.lanes(width:proxy.size.width)
            ZStack {
                HStack(spacing:0) {
                    HStack(spacing:5) {
                        CompactCPU(percent:state.cpuPercent,thermal:state.thermalState,showThermal:lanes.wing>=62)
                        if lanes.wing>=94,state.liveActivity != .idle,state.liveActivity != .music {
                            Image(systemName:state.activityIcon).font(.system(size:10,weight:.semibold))
                                .help(state.activityLabel).accessibilityLabel(state.activityLabel)
                            if let value=state.liveActivity == .timer ? state.focusText:state.eventValue {
                                Text(value).font(.system(size:9,weight:.semibold,design:.monospaced)).monospacedDigit()
                            }
                        }
                    }.frame(width:lanes.wing,alignment:.leading)
                    Color.clear.frame(width:lanes.center).allowsHitTesting(false)
                    HStack(spacing:4) {
                        // User chose a clean collapsed header: battery only on the right.
                        // Music remains fully accessible after opening the center button.
                        TinyBattery(power:state.battery)
                    }.frame(width:lanes.wing,alignment:.trailing)
                }
                // Independent fixed center lane, unaffected by unequal side contents.
                Button(action:state.togglePin) {
                    Text(state.compactDate()+" "+state.time())
                        .font(.system(size:10,weight:.semibold,design:.monospaced)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.9)
                        .frame(maxWidth:.infinity,maxHeight:.infinity).contentShape(Rectangle())
                }.buttonStyle(.plain).frame(width:lanes.center,height:proxy.size.height)
                 .help("Раскрыть Macintosh Island").accessibilityLabel("Раскрыть Macintosh Island, "+state.compactDate()+" "+state.time())
            }.foregroundStyle(silver)
        }
    }
}
struct WeekStrip: View,Equatable {
    let week:[Date]
    let day:Date
    var body: some View {
        HStack(spacing: 5) {
            ForEach(week,id:\.self) {date in
                let today=Calendar.current.isDate(date,inSameDayAs:day)
                VStack(spacing: 2) {
                    Text(date.formatted(.dateTime.locale(Locale(identifier:"ru_RU")).weekday(.abbreviated)))
                        .font(.system(size: 8, weight: .medium, design:.monospaced))
                    Text(String(Calendar.current.component(.day, from: date)))
                        .font(.system(size: 12, weight: .semibold, design:.monospaced))
                }.foregroundStyle(today ? graphite : ash)
                 .frame(maxWidth: .infinity).padding(.vertical, 4)
                 .background(today ? silver : Color.clear, in: RoundedRectangle(cornerRadius: 3))
                 .accessibilityLabel(date.formatted(date: .complete, time: .omitted))
            }
        }
    }
}
// Bounded scalar history only: no audio samples, frequencies, or BPM.
// Older values occupy the left; newest genuine energy occupies the right.
struct RetroEnergyHistory:Equatable {
    static let count=21
    private(set) var values:[Double]=[]
    static func clamp(_ value:Double)->Double {value.isFinite ? max(0,min(1,value)):0}
    mutating func append(_ value:Double){
        values.append(Self.clamp(value))
        if values.count>Self.count {values.removeFirst(values.count-Self.count)}
    }
    mutating func clear(){values.removeAll(keepingCapacity:true)}
    var padded:[Double] {Array(repeating:0,count:max(0,Self.count-values.count))+values}
    static func height(_ value:Double)->CGFloat {
        let v=clamp(value)
        guard v>0.015 else{return 0}
        return CGFloat(max(1,Int((v*7).rounded()))*2)
    }
}
struct RhythmVisualFrame:Equatable {
    let history:RetroEnergyHistory
    let level:Double
    var heights:[CGFloat] {history.padded.map{RetroEnergyHistory.height($0)}}
}
final class RhythmVisualModel:ObservableObject {
    @Published private(set) var frame=RhythmVisualFrame(history:RetroEnergyHistory(),level:0)
    private var history=RetroEnergyHistory()
    // Single publication; if the pixel heights and rounded meter did not
    // change, keep the current view instead of issuing a redundant redraw.
    func update(level:Double,signal:Bool) {
        guard signal else{clear();return}
        history.append(level)
        let next=RhythmVisualFrame(history:history,level:(RetroEnergyHistory.clamp(level)*100).rounded()/100)
        if frame.heights != next.heights || frame.level != next.level {frame=next}
    }
    func clear(){
        history.clear()
        if !frame.history.values.isEmpty || frame.level != 0 {frame=RhythmVisualFrame(history:RetroEnergyHistory(),level:0)}
    }
}
struct RhythmMeterView:View {
    @ObservedObject var visual:RhythmVisualModel
    var body:some View {ProgressView(value:visual.frame.level).tint(silver).frame(width:55).accessibilityLabel("Энергия сигнала")}
}
struct RetroEnergyBars:View {
    @ObservedObject var visual:RhythmVisualModel
    let reduceMotion:Bool
    var body:some View {
        HStack(alignment:.center,spacing:3) {
            ForEach(Array(visual.frame.history.padded.enumerated()),id:\.offset){item in
                let h=RetroEnergyHistory.height(item.element)
                ZStack {
                    if h>0 {
                        Rectangle().fill(Color.black.opacity(0.9)).frame(width:4,height:h+1)
                        Rectangle().fill(silver).frame(width:2,height:h)
                    }
                }.frame(width:4,height:15)
            }
        }.frame(width:142,height:15)
         .animation(reduceMotion ? nil : .easeOut(duration:0.14),value:visual.frame.heights)
         .accessibilityLabel("Пиксельный индикатор недавней энергии сигнала Музыки")
    }
}
struct IslandShell:Shape {
    var attached:Bool
    var expanded:Bool
    func path(in rect:CGRect)->Path {
        let radius=min(CGFloat(expanded ? 24:20),rect.width/2,rect.height/2)
        guard attached else{return Path(roundedRect:rect,cornerSize:CGSize(width:radius,height:radius))}
        // A small upper radius allows a visually continuous black join at the
        // physical notch's safe lower edge, with rounded lower corners.
        let top=min(CGFloat(4),radius)
        var p=Path()
        p.move(to:CGPoint(x:rect.minX+top,y:rect.minY))
        p.addLine(to:CGPoint(x:rect.maxX-top,y:rect.minY))
        p.addQuadCurve(to:CGPoint(x:rect.maxX,y:rect.minY+top),control:CGPoint(x:rect.maxX,y:rect.minY))
        p.addLine(to:CGPoint(x:rect.maxX,y:rect.maxY-radius))
        p.addQuadCurve(to:CGPoint(x:rect.maxX-radius,y:rect.maxY),control:CGPoint(x:rect.maxX,y:rect.maxY))
        p.addLine(to:CGPoint(x:rect.minX+radius,y:rect.maxY))
        p.addQuadCurve(to:CGPoint(x:rect.minX,y:rect.maxY-radius),control:CGPoint(x:rect.minX,y:rect.maxY))
        p.addLine(to:CGPoint(x:rect.minX,y:rect.minY+top))
        p.addQuadCurve(to:CGPoint(x:rect.minX+top,y:rect.minY),control:CGPoint(x:rect.minX,y:rect.minY))
        p.closeSubpath()
        return p
    }
}
struct IslandView: View {
    @ObservedObject var state: IslandState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        VStack(spacing:0) {
            capsule
            if state.rhythmSignal {
                RetroEnergyBars(visual:state.rhythmVisual,reduceMotion:reduceMotion)
                    .padding(.top,2).padding(.bottom,1)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
         .animation(reduceMotion ? nil : .easeInOut(duration:0.30),value:state.rhythmSignal)
         .onHover {state.hover($0)}
    }
    @ViewBuilder private var capsule:some View {
        if state.notchAttached && !state.expanded && state.liveActivity == .idle {
            CompactIslandHeader(state:state).padding(.horizontal,6)
                .frame(maxWidth:.infinity,maxHeight:.infinity)
                .background(Color.black,in:IslandShell(attached:true,expanded:false))
                .clipShape(IslandShell(attached:true,expanded:false))
        } else {
        VStack(spacing: 9) {
            if !state.expanded {
                CompactIslandHeader(state:state).frame(height:22)
            } else {
            HStack(spacing: 9) {
                PixelFace().frame(width: 20, height: 19)
                    .scaleEffect(reduceMotion ? 1 : (state.eventPulse ? 1.08 : 1))
                    .animation(reduceMotion ? nil : .easeInOut(duration:0.42),value:state.eventPulse)
                Button(action: state.togglePin) {
                    HStack(spacing: 5) {
                        if !state.expanded && state.liveActivity != .idle {
                            Image(systemName:state.activityIcon).font(.system(size:12))
                            if state.liveActivity == .music || state.liveActivity == .timer {
                                Text(state.activityLabel).font(.system(size:10,weight:.semibold,design:.monospaced)).monospacedDigit().lineLimit(1).truncationMode(.tail).frame(maxWidth:128,alignment:.leading)
                            } else if let value=state.eventValue {
                                Text(value).font(.system(size:12,weight:.semibold,design:.monospaced)).monospacedDigit()
                            }
                        } else {
                            Text(state.time()).font(.system(size:15,weight:.bold,design:.monospaced)).monospacedDigit()
                        }
                        if state.expanded {
                            Text(state.shortDate()).font(.system(size:10,weight:.medium,design:.monospaced)).foregroundStyle(ash)
                        } else {
                            Text(state.liveActivity == .idle ? state.compactDate() : state.compactDate()+" "+state.time())
                                .font(.system(size:9,weight:.medium,design:.monospaced)).monospacedDigit().foregroundStyle(ash).fixedSize(horizontal:true,vertical:false).layoutPriority(1)
                        }
                    }
                }.buttonStyle(.plain)
                 .accessibilityLabel((state.pinned ? "Открепить панель" : "Раскрыть панель") + (state.liveActivity == .idle ? "" : ": "+state.activityLabel))
                 .help(state.liveActivity == .idle ? "Нажмите, чтобы раскрыть / открепить" : state.activityLabel+" · Нажмите для подробностей")
                Spacer(minLength: 2)
                TinyBattery(power: state.battery)
                Button { state.expanded ? state.collapse() : state.togglePin() } label: {
                    Image(systemName: state.expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10, weight: .semibold)).foregroundStyle(silver)
                        .frame(width: 19, height: 19)
                }.buttonStyle(.plain).help(state.expanded ? "Свернуть" : "Раскрыть")
                 .accessibilityLabel(state.expanded ? "Свернуть панель" : "Раскрыть панель")
                if state.expanded {
                    Button(action: state.quit) {
                        Image(systemName:"xmark").font(.system(size: 10, weight:.semibold)).frame(width: 19,height:19)
                    }.buttonStyle(.plain).help("Закрыть Macintosh Island").accessibilityLabel("Закрыть приложение")
                }
            }
            .frame(height: 22)
            }
            if !state.expanded,let progress=state.liveProgress {
                ProgressView(value:progress).progressViewStyle(.linear).tint(silver).frame(height:3).padding(.top,-4)
                    .accessibilityLabel("Текущий прогресс активности")
            }
            if state.expanded {
                ScrollView { VStack(spacing:8) {
                Divider().overlay(Color.white.opacity(0.10))
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(state.dateLabel()).font(.system(size: 11, weight:.semibold, design:.monospaced))
                        Text(state.battery.explanation).font(.system(size: 10, design:.monospaced)).foregroundStyle(ash)
                        Text(state.network.label).font(.system(size: 9, design:.monospaced)).foregroundStyle(ash)
                        CompactCPU(percent:state.cpuPercent,thermal:state.thermalState)
                    }
                    Spacer()
                    Text(state.time(seconds:true)).font(.system(size: 18, weight:.medium, design:.monospaced))
                        .monospacedDigit()
                }
                if !state.eventText.isEmpty {
                    Text(state.eventText).font(.system(size:9,weight:.semibold,design:.monospaced)).frame(maxWidth:.infinity,alignment:.leading).padding(5).background(Color.white.opacity(0.06),in:RoundedRectangle(cornerRadius:5))
                }
                HStack(spacing:8) {
                    Button {state.showHistory.toggle()} label:{Label("События",systemImage:state.showHistory ? "clock.arrow.circlepath" : "clock")}
                        .help("История внутренних событий Island").accessibilityLabel("История локальных событий")
                    Button {state.showOptimization.toggle()} label:{Label("Система",systemImage:"waveform.path.ecg")}
                        .help("Оптимизация: только локальные показатели").accessibilityLabel("Системные показатели")
                    Spacer()
                    if state.showHistory || state.showOptimization {
                        Button {state.showHistory=false;state.showOptimization=false} label:{Image(systemName:"arrow.uturn.left")}
                            .help("На главную").accessibilityLabel("На главную")
                    }
                }.font(.system(size:10,design:.monospaced)).controlSize(.small)
                if state.showHistory {
                    VStack(alignment:.leading,spacing:5) {
                        Text("СОБЫТИЯ ТОЛЬКО ЭТОГО ПРИЛОЖЕНИЯ").font(.system(size:8,weight:.semibold,design:.monospaced)).foregroundStyle(ash)
                        if state.history.isEmpty {Text("Пока нет событий").font(.system(size:9,design:.monospaced)).foregroundStyle(ash)}
                        ForEach(state.history.prefix(5)) { event in
                            HStack {Text(event.when.formatted(date:.omitted,time:.shortened));Spacer();Text(event.text).lineLimit(1)}.font(.system(size:9,design:.monospaced))
                        }
                    }.padding(7).background(Color.white.opacity(0.06),in:RoundedRectangle(cornerRadius:7))
                } else if state.showOptimization {
                    VStack(alignment:.leading,spacing:6) {
                        Text("ПОКАЗАТЕЛИ • БЕЗ ОЧИСТКИ").font(.system(size:9,weight:.semibold,design:.monospaced)).foregroundStyle(ash)
                        if let m=state.metrics {
                            HStack {Text("CPU за ~5 с");Spacer();Text(state.cpuPercent.map{"\($0)%"} ?? "—")}
                            HStack {Text("Тепловой статус");Spacer();Text(ThermalLabel.text(state.thermalState))}
                                .help("Обороты вентилятора RPM публично не доступны; показан реальный тепловой статус")
                            HStack {Text("Нагрузка 1 мин");Spacer();Text(m.loadLabel)}
                            HStack {Text("Физическая память");Spacer();Text(m.memoryLabel)}
                            HStack {Text("Доступно на диске");Spacer();Text(m.storageLabel)}
                        } else {Text("Данные уточняются").foregroundStyle(ash)}
                        Text("Нагрузка — не процент CPU; давление памяти смотрите в Мониторинге системы.").font(.system(size:8,design:.monospaced)).foregroundStyle(ash)
                        HStack {
                            Button("Мониторинг") {OptimizationMetrics.open("com.apple.ActivityMonitor")}
                            Button("Настройки") {OptimizationMetrics.open("com.apple.systempreferences")}
                        }.controlSize(.small)
                    }.font(.system(size:10,design:.monospaced)).padding(8).background(Color.white.opacity(0.06),in:RoundedRectangle(cornerRadius:7))
                } else {
                WeekStrip(week:state.week(),day:Calendar.current.startOfDay(for:state.now)).equatable()
                HStack(spacing: 8) {
                    Image(systemName:"timer").font(.system(size:12)).foregroundStyle(ash).accessibilityLabel("Таймер")
                    Text(state.focusText).font(.system(size: 13, weight:.semibold, design:.monospaced)).monospacedDigit()
                    ProgressView(value: state.focusProgress).progressViewStyle(.linear).tint(silver).frame(maxWidth:.infinity)
                    Button(state.focusRunning ? "Стоп" : "Пуск") { state.toggleFocus() }
                        .buttonStyle(.bordered).controlSize(.small).font(.system(size: 10, design:.monospaced))
                        .accessibilityLabel(state.focusRunning ? "Остановить таймер" : "Запустить таймер на 5 минут")
                }
                Toggle("Показать музыку", isOn: $state.showMusic).font(.system(size: 10, design:.monospaced))
                    .toggleStyle(.switch).controlSize(.mini)
                    .help("Читать только текущую песню из уже открытой Музыки после разрешения macOS")
                if state.showMusic {
                    VStack(alignment:.leading,spacing:4) {
                        HStack(spacing:6) {
                            Image(systemName:"music.note").foregroundStyle(ash)
                            Text(state.music.name.isEmpty ? state.music.label : state.music.name).lineLimit(1).truncationMode(.tail)
                            Spacer(minLength:0)
                            if state.music.availability == .playing || state.music.availability == .paused {
                                Text(state.music.label).font(.system(size:8,design:.monospaced)).foregroundStyle(ash)
                            }
                        }.font(.system(size:10,weight:.semibold,design:.monospaced))
                        if !state.music.artist.isEmpty { Text(state.music.artist).font(.system(size:9,design:.monospaced)).lineLimit(1).foregroundStyle(ash) }
                        if let duration=state.music.duration,duration>0,state.music.seekable {
                            VStack(spacing:3) {
                                Slider(value:Binding(get:{state.seekValue},set:{state.stageSeek($0)}),in:0...Double(duration),step:1,onEditingChanged:{ editing in if editing {state.beginSeek()} else {state.commitSeek()} })
                                    .tint(silver).disabled(!state.seekEnabled && !state.seeking)
                                    .accessibilityLabel("Позиция воспроизведения").help("Перетащите ползунок. Перемотка применяется после отпускания.")
                                HStack {
                                    Text(IslandState.formatMediaTime(state.seekValue)).monospacedDigit()
                                    Spacer()
                                    if state.seeking {Button("Перейти") {state.commitSeek()}.controlSize(.mini)}
                                    Text(IslandState.formatMediaTime(Double(duration))).monospacedDigit()
                                }.font(.system(size:9,design:.monospaced)).foregroundStyle(ash)
                            }
                        } else if let progress=state.music.progress {ProgressView(value:progress).progressViewStyle(.linear).tint(silver)}
                        if state.music.availability == .denied { Text("Конфиденциальность → Автоматизация").font(.system(size:8,design:.monospaced)).foregroundStyle(ash) }
                        HStack(spacing:8) {
                            Button {state.controlMusic(.previous)} label:{Image(systemName:"backward.fill")}.help("Предыдущий трек").accessibilityLabel("Предыдущий трек")
                            Button {state.seekRelative(-15)} label:{Image(systemName:"gobackward.15")}.help("Назад на 15 секунд").accessibilityLabel("Назад на 15 секунд").disabled(!state.seekEnabled)
                            Button {state.controlMusic(.playPause)} label:{Image(systemName:state.music.playing ? "pause.fill":"play.fill")}.help("Пауза/воспроизведение").accessibilityLabel(state.music.playing ? "Пауза":"Воспроизведение")
                            Button {state.seekRelative(15)} label:{Image(systemName:"goforward.15")}.help("Вперёд на 15 секунд").accessibilityLabel("Вперёд на 15 секунд").disabled(!state.seekEnabled)
                            Button {state.controlMusic(.next)} label:{Image(systemName:"forward.fill")}.help("Следующий трек").accessibilityLabel("Следующий трек")
                            Spacer()
                        }.controlSize(.small).disabled(state.commandPending || state.music.availability == .notRunning || state.music.availability == .denied || state.music.availability == .unavailable || state.music.availability == .waiting || state.music.availability == .off)
                        HStack(spacing:8) {
                            Button {state.toggleShuffle()} label:{Label(state.music.shuffleEnabled == true ? "Случайно: вкл":"Случайно: выкл",systemImage:"shuffle")}.disabled(state.music.shuffleEnabled == nil || state.commandPending).help("Переключить случайный порядок")
                            Button {state.cycleRepeat()} label:{Label("Повтор: "+(state.music.repeatMode?.label ?? "—"),systemImage:state.music.repeatMode == .one ? "repeat.1":"repeat")}.disabled(state.music.repeatMode == nil || state.commandPending).help("Переключить повтор: все, один, выключено")
                        }.font(.system(size:9,design:.monospaced)).controlSize(.small)
                        Text(state.output.name).font(.system(size:9,design:.monospaced)).lineLimit(1).foregroundStyle(ash)
                        if state.output.adjustable {
                            HStack {
                                Slider(value:Binding(get:{state.volumeDraft},set:{state.stageVolume($0)}),in:0...1).tint(silver).accessibilityLabel("Предлагаемая громкость")
                                Button("Применить") {state.applyVolume()}.controlSize(.small)
                            }
                        }
                        Button("Настройки звука") {OutputAudio.openSoundSettings()}.buttonStyle(.plain).font(.system(size:9,design:.monospaced)).help("Системные настройки → Звук")
                        if #available(macOS 14.2,*) {
                            Toggle("Ритм музыки",isOn:Binding(get:{state.rhythmEnabled},set:{state.setRhythm($0)})).toggleStyle(.switch).controlSize(.mini)
                                .help("Разрешите анализ только реального воспроизведения Музыки; пауза отключает захват, возобновление включает. После первого доступного сигнала настройка запоминается. Требуется отдельное разрешение macOS; записи нет. Выключите здесь в любой момент.")
                            HStack {
                                if state.rhythmEnabled || state.rhythmStatus != "Выключено" {
                                    Text(state.rhythmStatus).font(.system(size:9,design:.monospaced)).foregroundStyle(ash)
                                }
                                Spacer()
                                if state.rhythmOn {RhythmMeterView(visual:state.rhythmVisual)}
                            }
                        }

                    }.padding(7).background(Color.white.opacity(0.06),in:RoundedRectangle(cornerRadius:7))
                }
                }
                HStack(spacing:6) {
                    Button {state.openQuick(.work)} label:{Image(systemName:"briefcase")}.help("Открыть рабочее пространство").accessibilityLabel("Работа")
                    Button {state.openQuick(.health)} label:{Image(systemName:"heart")}.help("Открыть Macintosh Health, не читать записи").accessibilityLabel("Macintosh Health")
                    Button {state.openQuick(.studio)} label:{Image(systemName:"paintbrush")}.help("Открыть Macintosh Studio").accessibilityLabel("Macintosh Studio")
                    Button {state.openQuick(.monitor)} label:{Image(systemName:"waveform.path.ecg")}.help("Мониторинг системы").accessibilityLabel("Мониторинг системы")
                    Button {state.openQuick(.systemCare)} label:{Image(systemName:"wrench.and.screwdriver")}.help("Macintosh System Care — локальная диагностика").accessibilityLabel("Macintosh System Care")
                }.font(.system(size:9,design:.monospaced)).controlSize(.mini)
                Toggle("Пиксельные часы в меню",isOn:$state.menuClock).font(.system(size:10,design:.monospaced)).toggleStyle(.switch).controlSize(.mini).help(state.menuClockStatus)
                Toggle("Часы справа", isOn: $state.sideClock).font(.system(size: 10, design:.monospaced))
                    .toggleStyle(.switch).controlSize(.mini)
                Toggle("На всех рабочих столах", isOn: $state.allSpaces).font(.system(size: 10, design:.monospaced))
                    .toggleStyle(.switch).controlSize(.mini)
                }}.frame(maxHeight:.infinity)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 9)
        .frame(maxWidth: .infinity, maxHeight:.infinity, alignment:.top)
        .foregroundStyle(silver)
        .background(state.notchAttached ? Color.black:graphite,in:IslandShell(attached:state.notchAttached,expanded:state.expanded))
        .overlay(IslandShell(attached:state.notchAttached,expanded:state.expanded).stroke(ash.opacity(state.notchAttached ? 0.10:0.38),lineWidth:1))
        .animation(reduceMotion ? nil : .easeInOut(duration:0.42),value:state.expanded)
        .clipShape(IslandShell(attached:state.notchAttached,expanded:state.expanded))
        }
    }
}

struct SideClockView: View {
    @ObservedObject var state: IslandState
    var body: some View {
        HStack(spacing:6) {
            PixelFace().frame(width: 14, height: 13)
            VStack(alignment:.leading, spacing:0) {
                Text(state.time()).font(.system(size: 15, weight:.semibold, design:.monospaced)).monospacedDigit()
                Text(state.shortDate().uppercased()).font(.system(size: 8, weight:.medium, design:.monospaced)).foregroundStyle(ash)
            }
            Spacer(minLength:2)
            Button { state.sideClock = false } label: {
                Image(systemName:"xmark").font(.system(size:8,weight:.semibold)).frame(width:14,height:14)
            }.buttonStyle(.plain).help("Скрыть дополнительные часы").accessibilityLabel("Скрыть дополнительные часы")
        }.padding(7).frame(maxWidth:.infinity,maxHeight:.infinity)
         .foregroundStyle(silver)
         .background(graphite, in: RoundedRectangle(cornerRadius:8))
         .overlay(RoundedRectangle(cornerRadius:8).stroke(ash.opacity(0.35),lineWidth:1))
    }
}
enum NotchAnchor {
    // NSScreen gives unobscured auxiliary areas on the left and right of notch.
    // Their central gap defines the anchor; no access to the menu bar itself.
    static func gap(frame:CGRect,topInset:CGFloat,left:CGRect,right:CGRect)->CGRect? {
        guard topInset>0,!left.isEmpty,!right.isEmpty,
              left.maxY>=frame.maxY-topInset,right.maxY>=frame.maxY-topInset,
              left.maxX>=frame.minX,right.minX<=frame.maxX,
              right.minX-left.maxX>=20,right.minX-left.maxX<frame.width*0.60 else{return nil}
        let center=(left.maxX+right.minX)/2
        guard center.isFinite,center>frame.minX,center<frame.maxX else{return nil}
        return CGRect(x:left.maxX,y:frame.maxY-topInset,width:right.minX-left.maxX,height:topInset)
    }
    static func center(frame:CGRect,topInset:CGFloat,left:CGRect,right:CGRect)->CGFloat? {
        gap(frame:frame,topInset:topInset,left:left,right:right)?.midX
    }
    // A small click-through seam, only inside the documented horizontal gap.
    // No blanket menu-bar overlay or input interception.
    static func bridge(gap:CGRect?,island:CGRect)->CGRect? {
        guard let gap,!gap.isEmpty,abs(gap.midX-island.midX)<1 else{return nil}
        let width=min(gap.width-2,island.width-8)
        let bottom=island.maxY-2
        let top=gap.maxY
        guard width>0,top>bottom,bottom>=gap.minY-8,top-bottom<=gap.height+8 else{return nil}
        return CGRect(x:gap.midX-width/2,y:bottom,width:width,height:top-bottom)
    }
}
struct IslandGeometry {
    static func frames(visible: CGRect, frame: CGRect, menuSafeTop: CGFloat, expanded: Bool, musicOn:Bool = false, mediaPlaying:Bool = false, optimizationOn:Bool = false, eventOn:Bool = false, activityOn:Bool = false, historyOn:Bool = false, progressOn:Bool = false,pulse:CGFloat=0,waveVisible:Bool=false,notchCenter:CGFloat?=nil) -> (island: CGRect, clock: CGRect, sideFits: Bool) {
        let attached=notchCenter.map{$0.isFinite && $0>=visible.minX && $0<=visible.maxX} ?? false
        let topLimit=min(visible.maxY,frame.maxY-menuSafeTop)
        let safeTop=topLimit-(attached ? 0:8)
        let center=attached ? (notchCenter ?? visible.midX):visible.midX
        let livePulse=expanded ? 0:max(0,min(1,pulse.isFinite ? pulse : 0))
        let tucked=attached && !expanded && !mediaPlaying && !eventOn && !activityOn && !progressOn && !waveVisible
        let desiredW:CGFloat = expanded ? 390 : (tucked ? 236 : (((mediaPlaying || eventOn || activityOn) ? 345 : 275)+14*livePulse))
        let w = min(desiredW, max(180,visible.width-20))
        let capsuleH:CGFloat = expanded ? (historyOn ? 370 : (optimizationOn ? 420 : (musicOn ? 610 : 380))) : (tucked ? 28 : ((progressOn ? 48 : (eventOn ? 44 : 40))+4*livePulse))
        let wantedH=capsuleH+(waveVisible ? 18:0)
        let h=min(wantedH,max(40,visible.height-20))
        let island = CGRect(x:max(visible.minX+6, min(center-w/2,visible.maxX-w-6)), y:safeTop-h, width:w,height:h)
        let clock = CGRect(x:visible.maxX-112-8, y:topLimit-8-45,width:112,height:45)
        return (island,clock,clock.minX >= island.maxX+12)
    }
}
final class FloatingPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
// Original deterministic 5×7 pixel glyphs, no system font or private menu-bar hooks.
enum PixelMenuClock {
    static let glyphs:[Character:[String]]=[
        "0":["01110","10001","10011","10101","11001","10001","01110"],
        "1":["00100","01100","00100","00100","00100","00100","01110"],
        "2":["01110","10001","00001","00010","00100","01000","11111"],
        "3":["11110","00001","00001","01110","00001","00001","11110"],
        "4":["00010","00110","01010","10010","11111","00010","00010"],
        "5":["11111","10000","10000","11110","00001","00001","11110"],
        "6":["01110","10000","10000","11110","10001","10001","01110"],
        "7":["11111","00001","00010","00100","01000","01000","01000"],
        "8":["01110","10001","10001","01110","10001","10001","01110"],
        "9":["01110","10001","10001","01111","00001","00001","01110"],
        ":":["000","010","010","000","010","010","000"],
        ".":["000","000","000","000","000","010","010"],
        " ":["000","000","000","000","000","000","000"]
    ]
    private static let formatter:DateFormatter={
        let f=DateFormatter();f.locale=Locale(identifier:"en_US_POSIX")
        f.calendar=Calendar(identifier:.gregorian);f.timeZone = .autoupdatingCurrent
        f.dateFormat="HH:mm:ss";return f
    }()
    static func label(_ date:Date)->String {formatter.string(from:date)}
    static func columns(_ label:String)->Int {
        max(0,label.reduce(0){$0+(glyphs[$1]?.first?.count ?? 3)+1}-1)
    }
    static func image(_ label:String)->NSImage {
        // Explicit 2x RGBA bitmap, no lazy drawing or text rendering.
        let pixel=3, width=columns(label)*pixel+6,height=32
        guard let rep=NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:width,pixelsHigh:height,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bitmapFormat:[],bytesPerRow:width*4,bitsPerPixel:32),let data=rep.bitmapData else{return NSImage(size:NSSize(width:width/2,height:16))}
        data.initialize(repeating:0,count:rep.bytesPerRow*height)
        var column=3
        for character in label {
            if let bitmap=glyphs[character] {
                for (r,line) in bitmap.enumerated() {
                    for (c,value) in line.enumerated() where value=="1" {
                        for y in 0..<pixel {for x in 0..<pixel {
                            let row=(5+r*pixel+y)*rep.bytesPerRow
                            let col=(column+c*pixel+x)*4
                            let offset=row+col
                            data[offset+3]=255
                        }}
                    }
                }
                column += ((bitmap.first?.count ?? 3)+1)*pixel
            } else {column += 4*pixel}
        }
        let size=NSSize(width:CGFloat(width)/2,height:16)
        rep.size=size
        let image=NSImage(size:size)
        image.addRepresentation(rep);image.isTemplate=true
        return image
    }
}
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let state = IslandState()
    private var island: FloatingPanel?
    private var clock: FloatingPanel?
    private var notchBridge:NSPanel?
    private var cancellables = Set<AnyCancellable>()
    private var observers: [NSObjectProtocol] = []
    private var workspaceObserver: NSObjectProtocol?
    private var statusItem: NSStatusItem?
    private var pixelClockItem:NSStatusItem?
    private var pixelClockMenuItem:NSMenuItem?
    private var showHideMenuItem: NSMenuItem?
    private var clocksMenuItem: NSMenuItem?
    private var spacesMenuItem: NSMenuItem?
    private var panelVisible = true
    private var scheduledLayout:DispatchWorkItem?
    private var pendingDisplayEvent:DispatchWorkItem?
    private var pendingFullLayout=false
    private var lastTarget:CGRect?
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        let menubar = NSMenu()
        let appItem = NSMenuItem()
        menubar.addItem(appItem)
        let menu = NSMenu(title: "Macintosh Island")
        menu.addItem(withTitle: "Завершить Macintosh Island", action:#selector(NSApplication.terminate(_:)), keyEquivalent:"q")
        appItem.submenu = menu
        NSApp.mainMenu = menubar
        state.quit = { NSApp.terminate(nil) }
        let p = FloatingPanel(contentRect: CGRect(x:0,y:0,width:242,height:40), styleMask:[.borderless,.nonactivatingPanel], backing:.buffered,defer:false)
        let c = FloatingPanel(contentRect: CGRect(x:0,y:0,width:112,height:45), styleMask:[.borderless,.nonactivatingPanel], backing:.buffered,defer:false)
        let islandHost = NSHostingController(rootView: IslandView(state:state))
        let clockHost = NSHostingController(rootView: SideClockView(state:state))
        islandHost.sizingOptions = []
        clockHost.sizingOptions = []
        p.contentViewController = islandHost
        c.contentViewController = clockHost
        for panel in [p,c] {
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.level = .floating
            panel.hidesOnDeactivate = false
            panel.isReleasedWhenClosed = false
            panel.isMovable = false
            panel.isFloatingPanel = true
            panel.collectionBehavior = state.allSpaces ? [.canJoinAllSpaces, .fullScreenNone] : [.moveToActiveSpace, .fullScreenNone]
        }
        island = p; clock = c
        // Read pointer location only for local hover verification of this app.
        // No global event monitor, capture, logging or storage.
        state.pointerInside = { [weak self] in
            guard let self,self.panelVisible,let panel=self.island,panel.isVisible else{return false}
            let point=NSEvent.mouseLocation
            return panel.frame.insetBy(dx:-2,dy:-2).contains(point) || (self.lastTarget?.insetBy(dx:-2,dy:-2).contains(point) ?? false)
        }
        let bridge=NSPanel(contentRect:NSRect(x:0,y:0,width:1,height:1),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        bridge.isOpaque=true;bridge.backgroundColor = .black
        bridge.hasShadow=false;bridge.hidesOnDeactivate=false;bridge.isReleasedWhenClosed=false
        bridge.isMovable=false;bridge.ignoresMouseEvents=true
        // Public menu level ONLY for the documented central gap; no input.
        bridge.level = .mainMenu
        bridge.collectionBehavior=state.allSpaces ? [.canJoinAllSpaces,.fullScreenNone] : [.moveToActiveSpace,.fullScreenNone]
        notchBridge=bridge
        configureStatusItem()
        configurePixelClock()
        state.$now.dropFirst().receive(on:RunLoop.main).sink { [weak self] value in self?.updatePixelClock(value) }.store(in:&cancellables)
        state.$menuClock.dropFirst().receive(on:RunLoop.main).sink { [weak self] _ in self?.configurePixelClock();self?.updateStatusMenu() }.store(in:&cancellables)
        state.$expanded.dropFirst().receive(on:RunLoop.main).sink { [weak self] _ in self?.scheduleLayout() }.store(in:&cancellables)
        state.$eventPulse.removeDuplicates().dropFirst().receive(on:RunLoop.main).sink { [weak self] _ in self?.scheduleLayout(pulseOnly:true) }.store(in:&cancellables)
        state.$rhythmSignal.removeDuplicates().dropFirst().receive(on:RunLoop.main).sink { [weak self] _ in
            self?.scheduleLayout()
        }.store(in:&cancellables)
        state.$showHistory.dropFirst().receive(on:RunLoop.main).sink { [weak self] _ in self?.scheduleLayout() }.store(in:&cancellables)
        state.$focusDeadline.dropFirst().receive(on:RunLoop.main).sink { [weak self] _ in self?.scheduleLayout() }.store(in:&cancellables)
        state.$showOptimization.dropFirst().receive(on:RunLoop.main).sink { [weak self] _ in self?.scheduleLayout() }.store(in:&cancellables)
        state.$eventText.map { !$0.isEmpty }.removeDuplicates().dropFirst().receive(on:RunLoop.main).sink { [weak self] _ in self?.scheduleLayout() }.store(in:&cancellables)
        state.$showMusic.dropFirst().receive(on:RunLoop.main).sink { [weak self] _ in self?.scheduleLayout() }.store(in:&cancellables)
        state.$music.map { $0.playing }.removeDuplicates().dropFirst().receive(on:RunLoop.main).sink { [weak self] _ in self?.scheduleLayout() }.store(in:&cancellables)
        state.$sideClock.dropFirst().receive(on:RunLoop.main).sink { [weak self] _ in self?.layout(animated:false); self?.updateStatusMenu() }.store(in:&cancellables)
        state.$allSpaces.dropFirst().receive(on:RunLoop.main).sink { [weak self] value in
            guard let self else { return }
            let behavior: NSWindow.CollectionBehavior = value ? [.canJoinAllSpaces,.fullScreenNone] : [.moveToActiveSpace,.fullScreenNone]
            self.island?.collectionBehavior = behavior
            self.clock?.collectionBehavior = behavior
            self.notchBridge?.collectionBehavior = behavior
            self.layout(animated:false)
            self.updateStatusMenu()
        }.store(in:&cancellables)
        state.observeDisplay(DisplayReading.sample())
        observers.append(NotificationCenter.default.addObserver(forName:NSApplication.didChangeScreenParametersNotification,object:nil,queue:.main){[weak self] _ in
            guard let self else{return}
            self.layout(animated:false)
            self.pendingDisplayEvent?.cancel()
            let work=DispatchWorkItem{[weak self] in self?.state.observeDisplay(DisplayReading.sample())}
            self.pendingDisplayEvent=work
            DispatchQueue.main.asyncAfter(deadline:.now()+0.4,execute:work)
        })
        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.activeSpaceDidChangeNotification, object:nil, queue:.main) { [weak self] _ in
            self?.state.collapse()
            self?.layout(animated:false)
        }
        layout(animated:false)
        p.orderFrontRegardless()
    }
    private func configureStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let icon = NSImage(size:NSSize(width:18,height:18), flipped:false) { _ in
            let bitmap = [
                "...............",
                "..###########..",
                "..#.........#..",
                "..#.#######.#..",
                "..#.#.#.#.#.#..",
                "..#.#..#..#.#..",
                "..#.#.#.#.#.#..",
                "..#.#.....#.#..",
                "..#.#######.#..",
                "..#.........#..",
                "..#......##.#..",
                "..###########..",
                "....#######....",
                "..............."
            ]
            NSColor.black.setFill()
            for (row,line) in bitmap.enumerated() {
                for (col,pixel) in line.enumerated() where pixel == "#" {
                    NSBezierPath(rect:NSRect(x:CGFloat(col)+1.5,y:CGFloat(13-row)+2,width:1,height:1)).fill()
                }
            }
            return true
        }
        icon.isTemplate = true
        if let button = item.button {
            button.image = icon; button.imagePosition = .imageOnly
            button.toolTip = "Macintosh Island"
            button.setAccessibilityLabel("Macintosh Island")
        }
        let statusMenu = NSMenu()
        statusMenu.autoenablesItems = false
        let first = NSMenuItem(title:"Скрыть панель", action:#selector(togglePanel(_:)), keyEquivalent:"")
        let clocks = NSMenuItem(title:"Часы справа", action:#selector(toggleSideClock(_:)), keyEquivalent:"")
        let spaces = NSMenuItem(title:"Все рабочие столы", action:#selector(toggleAllSpaces(_:)), keyEquivalent:"")
        let pixelClock = NSMenuItem(title:"Пиксельные часы в меню",action:#selector(togglePixelClock(_:)),keyEquivalent:"")
        pixelClockMenuItem=pixelClock
        [first,clocks,pixelClock,spaces].forEach { $0.target = self; statusMenu.addItem($0) }
        statusMenu.addItem(.separator())
        let close = NSMenuItem(title:"Закрыть Macintosh Island",action:#selector(quitFromMenu(_:)),keyEquivalent:"")
        close.target = self; statusMenu.addItem(close)
        showHideMenuItem = first; clocksMenuItem = clocks; spacesMenuItem = spaces
        item.menu = statusMenu; statusItem = item
        updateStatusMenu()
    }
    private func configurePixelClock(){
        if state.menuClock {
            if pixelClockItem==nil {
                let label=PixelMenuClock.label(state.now)
                let item=NSStatusBar.system.statusItem(withLength:PixelMenuClock.image(label).size.width+8)
                item.autosaveName="MacintoshIslandCompactPixelClock"
                item.isVisible=true
                let menu=NSMenu()
                let hide=NSMenuItem(title:"Скрыть пиксельные часы",action:#selector(togglePixelClock(_:)),keyEquivalent:"")
                hide.target=self;menu.addItem(hide)
                item.menu=menu
                pixelClockItem=item
            }
            updatePixelClock(state.now)
        } else if let item=pixelClockItem {
            NSStatusBar.system.removeStatusItem(item)
            pixelClockItem=nil
            state.menuClockStatus="Часы в меню: выключены"
        }
    }
    private func updatePixelClock(_ date:Date){
        guard state.menuClock,let item=pixelClockItem,let button=item.button else{return}
        let label=PixelMenuClock.label(date)
        let image=PixelMenuClock.image(label)
        button.image=image;button.imageScaling = .scaleNone
        button.imagePosition = .imageOnly
        if abs(item.length-(image.size.width+8))>0.5 {item.length=image.size.width+8}
        button.toolTip="Пиксельные часы Macintosh · "+state.dateLabel()+" "+label
        button.setAccessibilityLabel("Время "+label)
        let status=item.isVisible ? "Часы в меню: зарегистрированы (macOS может скрывать из-за места)" : "Часы в меню: скрыты macOS"
        if state.menuClockStatus != status {state.menuClockStatus=status}
    }
    @objc private func togglePixelClock(_ sender:Any?){state.menuClock.toggle()}
    private func updateStatusMenu() {
        showHideMenuItem?.title = panelVisible ? "Скрыть панель" : "Показать панель"
        clocksMenuItem?.title = state.sideClock ? "Скрыть часы справа" : "Открыть часы справа"
        clocksMenuItem?.state = state.sideClock ? .on : .off
        spacesMenuItem?.state = state.allSpaces ? .on : .off
        pixelClockMenuItem?.state=state.menuClock ? .on : .off
    }
    @objc private func togglePanel(_ sender: Any?) {
        panelVisible.toggle()
        state.collapse()
        if panelVisible { layout(animated:false); island?.orderFrontRegardless() }
        else { island?.orderOut(nil);notchBridge?.orderOut(nil) }
        updateStatusMenu()
    }
    @objc private func toggleSideClock(_ sender: Any?) {
        state.sideClock.toggle()
        layout(animated:false); updateStatusMenu()
    }
    @objc private func toggleAllSpaces(_ sender: Any?) {
        state.allSpaces.toggle()
        updateStatusMenu()
    }
    @objc private func quitFromMenu(_ sender: Any?) { NSApp.terminate(nil) }
    // Gather simultaneous state changes into one target frame per run-loop slice.
    // A structural morph overrides a pulse-only request; avoids stacking animations.
    private func scheduleLayout(pulseOnly:Bool=false){
        pendingFullLayout = pendingFullLayout || !pulseOnly
        guard scheduledLayout==nil else{return}
        let work=DispatchWorkItem{[weak self] in
            guard let self else{return}
            let full=self.pendingFullLayout
            self.pendingFullLayout=false;self.scheduledLayout=nil
            self.layout(animated:true,pulseOnly:!full)
        }
        scheduledLayout=work
        DispatchQueue.main.asyncAfter(deadline:.now()+0.018,execute:work)
    }
    func layout(animated: Bool,pulseOnly:Bool=false) {
        guard let p = island, let c = clock, let screen = p.screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let notchGap=NotchAnchor.gap(frame:screen.frame,topInset:screen.safeAreaInsets.top,left:screen.auxiliaryTopLeftArea ?? .zero,right:screen.auxiliaryTopRightArea ?? .zero)
        let notchCenter=notchGap?.midX
        if state.notchAttached != (notchCenter != nil) {state.notchAttached=notchCenter != nil;p.hasShadow=notchCenter==nil}
        let frames = IslandGeometry.frames(visible:screen.visibleFrame, frame:screen.frame,menuSafeTop:screen.safeAreaInsets.top,expanded:state.expanded,musicOn:state.showMusic,mediaPlaying:state.music.playing,optimizationOn:state.showOptimization,eventOn:!state.eventText.isEmpty,activityOn:state.liveActivity != .idle,historyOn:state.showHistory,progressOn:state.liveProgress != nil,pulse:NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? 0 : CGFloat(state.eventPulse ? 1:0),waveVisible:state.rhythmSignal,notchCenter:notchCenter)
        if !animated || lastTarget != frames.island {
            lastTarget=frames.island
            if animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = pulseOnly ? 0.17 : 0.42
                    ctx.timingFunction = CAMediaTimingFunction(controlPoints:0.20,0.75,0.28,1.0)
                    p.animator().setFrame(frames.island,display:true)
                }
            } else {
                p.setFrame(frames.island,display:true)
            }
        }
        if panelVisible && !p.isVisible { p.orderFrontRegardless() }
        if !panelVisible && p.isVisible { p.orderOut(nil) }
        if let bridge=notchBridge {
            if panelVisible,let rect=NotchAnchor.bridge(gap:notchGap,island:frames.island) {
                if bridge.frame != rect {bridge.setFrame(rect,display:true)}
                if !bridge.isVisible {bridge.orderFrontRegardless()}
            } else {bridge.orderOut(nil)}
        }
        if c.frame != frames.clock {c.setFrame(frames.clock,display:true)}
        if state.sideClock && frames.sideFits {
            if !c.isVisible {c.orderFrontRegardless()}
        } else if c.isVisible {c.orderOut(nil)}
    }
    func applicationWillTerminate(_ notification: Notification) {
        state.pauseRhythmForQuit()
        pendingDisplayEvent?.cancel()
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        if let pixelClockItem {NSStatusBar.system.removeStatusItem(pixelClockItem)}
        if let workspaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver) }
        observers.forEach(NotificationCenter.default.removeObserver)
    }
}
func selfTest() -> Bool {
    let state = IslandState(startClock:false, preferences:nil)
    for width:CGFloat in [180,224,236,275,345,390] {
        let lanes=CompactHeaderGeometry.lanes(width:width)
        guard lanes.wing>=0,lanes.center>0,
              abs(lanes.wing+lanes.center/2-width/2)<0.001,
              abs(2*lanes.wing+lanes.center-width)<0.001 else{return false}
    }
    let idleLanes=CompactHeaderGeometry.lanes(width:224)
    guard idleLanes.wing>=62 else{return false}
    let cpuA=HostCPUTicks(user:100,system:200,idle:300,nice:0)
    let cpuB=HostCPUTicks(user:130,system:210,idle:350,nice:10)
    guard HostCPUTicks.percent(from:cpuA,to:cpuB)==50,HostCPUTicks.percent(from:cpuA,to:cpuA)==nil,
          HostCPUTicks.percent(from:HostCPUTicks(user:UInt32.max-5,system:0,idle:0,nice:0),to:HostCPUTicks(user:4,system:0,idle:10,nice:0))==50,
          ThermalLabel.text(.nominal)=="Норма",ThermalLabel.text(.critical)=="Критическое" else{return false}
    print("Public aggregate host CPU tick API available: \(HostCPUTicks.sample() != nil)")
    // Synthetic contradictory hover events are resolved against actual local hit data.
    guard HoverPolicy.inside(signal:false,actual:true),
          !HoverPolicy.mayCollapse(pinned:false,seeking:false,inside:true),
          HoverPolicy.mayCollapse(pinned:false,seeking:false,inside:false),
          !HoverPolicy.mayCollapse(pinned:true,seeking:false,inside:false),
          !HoverPolicy.mayCollapse(pinned:false,seeking:true,inside:false),
          !HoverPolicy.mayExpand(inside:true,suppressed:true),
          HoverPolicy.mayExpand(inside:true,suppressed:false),
          state.compactDate().count==5,state.compactDate().contains(".") else{return false}
    let visual=RhythmVisualModel()
    visual.update(level:0.7,signal:true)
    guard visual.frame.level==0.7,visual.frame.heights.last==RetroEnergyHistory.height(0.7) else{return false}
    for _ in 0..<24 {visual.update(level:0.7,signal:true)}
    let stableVisual=visual.frame
    visual.update(level:0.701,signal:true)
    guard visual.frame==stableVisual else{return false}
    visual.update(level:0,signal:false)
    guard visual.frame.level==0,visual.frame.history.values.isEmpty else{return false}
    let audio1=OutputAudio(device:10,name:"Test",volume:0.25,adjustable:true,muted:false)
    let audio2=OutputAudio(device:10,name:"Test",volume:0.42,adjustable:true,muted:false)
    let muted=OutputAudio(device:10,name:"Test",volume:0.42,adjustable:true,muted:true)
    let route=OutputAudio(device:11,name:"Other",volume:nil,adjustable:false,muted:nil)
    let battery=PowerStatus(percent:62,charging:false,feed:.battery,chargingKnown:true)
    let ac=PowerStatus(percent:62,charging:true,feed:.external,chargingKnown:true)
    let full=PowerStatus(percent:100,charging:false,feed:.external,chargingKnown:true)
    let display1=DisplayReading(count:1,sizes:["1280x800@2"])
    let display2=DisplayReading(count:2,sizes:["1280x800@2","1920x1080@1"])
    guard LocalEventDetector.audio(audio1,audio1)==nil,
          LocalEventDetector.audio(audio1,audio2)?.value=="42%",
          LocalEventDetector.audio(audio2,muted)?.icon=="speaker.slash.fill",
          LocalEventDetector.audio(muted,route)?.key=="route",
          LocalEventDetector.power(battery,ac)?.text=="Питание подключено",
          LocalEventDetector.power(ac,battery)?.text=="Питание от батареи",
          LocalEventDetector.power(ac,full)?.text=="Зарядка приостановлена",
          LocalEventDetector.power(ac,PowerStatus(percent:100,charging:false,feed:.external))==nil,
          LocalEventDetector.network(.unknown,.connected)==nil,
          LocalEventDetector.network(.connected,.offline)?.icon=="wifi.slash",
          LocalEventDetector.display(display1,display2)?.value=="2",
          LocalEventDetector.display(display2,display1)?.text=="Дисплей отключён · 1" else{return false}
    state.signal(IslandSignal(key:"sound",icon:"speaker.wave.2",value:"25%",text:"Test 25%"))
    state.signal(IslandSignal(key:"sound",icon:"speaker.wave.2",value:"42%",text:"Test 42%"))
    guard state.history.count==1,state.eventValue=="42%",state.history.first?.text=="Test 42%" else{return false}
    state.eventText=""
    var envelope=RhythmEstimate()
    envelope.update(rms:0)
    guard envelope.level==0,!state.rhythmEnabled,!state.rhythmOn,
          RhythmActivationPolicy.action(enabled:false,sourceAvailable:true,playing:true,active:false) == .idle,
          RhythmActivationPolicy.action(enabled:true,sourceAvailable:true,playing:false,active:false) == .idle,
          RhythmActivationPolicy.action(enabled:true,sourceAvailable:true,playing:true,active:false) == .start,
          RhythmActivationPolicy.action(enabled:true,sourceAvailable:true,playing:true,active:true) == .validate,
          RhythmActivationPolicy.action(enabled:true,sourceAvailable:true,playing:false,active:true) == .suspend,
          RhythmActivationPolicy.action(enabled:true,sourceAvailable:false,playing:false,active:true) == .disable else{return false}
    let fixture:[Float]=[0.5,-0.5,0.5,-0.5]
    let rms=fixture.withUnsafeBufferPointer{RhythmEstimate.rms($0.baseAddress!,count:$0.count)}
    envelope.update(rms:rms)
    guard abs(rms-0.5)<0.00001,envelope.level>0.5 else{return false}
    for _ in 0..<100 {envelope.update(rms:0)}
    guard envelope.level<0.02 else{return false}
    // Mock every partial allocation/start outcome; never invokes actual HAL.
    let cleanupCases:[(Bool,Bool,Bool,Bool,[RhythmCleanupStep])]=[
        (false,false,false,false,[]),
        (false,false,false,true,[.destroyTap]),
        (false,false,true,true,[.destroyAggregate,.destroyTap]),
        (false,true,true,true,[.destroyProc,.destroyAggregate,.destroyTap]),
        (true,true,true,true,[.stopDevice,.destroyProc,.destroyAggregate,.destroyTap])
    ]
    for (started,proc,aggregate,tap,expected) in cleanupCases {
        var actual:[RhythmCleanupStep]=[]
        RhythmCleanupPlan.run(startAttempted:started,hasProc:proc,hasAggregate:aggregate,hasTap:tap){actual.append($0)}
        guard actual==expected else{return false}
    }
    let scalar=RhythmScalar();scalar.feed(0.5,now:10)
    guard scalar.snapshot(now:10.1).1,!scalar.snapshot(now:11).1 else{return false}
    let docs=URL(fileURLWithPath:"/example/Documents")
    let island=URL(fileURLWithPath:"/example/Workspace/island/Macintosh Island.app")
    let moved=URL(fileURLWithPath:"/example/Applications/Macintosh Island.app")
    guard QuickAppLocation.destination(.systemCare,documents:docs,islandBundle:island)?.0.path=="/example/Workspace/system-care/Macintosh System Care.app",
          QuickAppLocation.destination(.systemCare,documents:nil,islandBundle:island)?.1=="local.macintosh.systemcare.public",
          QuickAppLocation.destination(.studio,documents:docs,islandBundle:moved)?.0.path=="/example/Documents/Macintosh Setup/studio/Macintosh Studio Native.app",
          QuickAppLocation.destination(.health,documents:docs,islandBundle:island)?.1=="local.macintosh.health.publicjournal",
          QuickAppLocation.destination(.work,documents:docs,islandBundle:island)?.0.path=="/example/Workspace/workspace-panel/Macintosh Workspace Panel.app",
          QuickAppLocation.destination(.work,documents:docs,islandBundle:island)?.1=="local.macintosh.workspace-panel",
          QuickAppLocation.destination(.work,documents:docs,islandBundle:moved)?.0.path=="/example/Documents/Macintosh Setup/workspace-panel/Macintosh Workspace Panel.app",
          QuickAppLocation.destination(.work,documents:nil,islandBundle:moved)==nil else{return false}
    let metrics=OptimizationMetrics.sample()
    guard metrics.cores>=1 && metrics.physicalMemory>0 && TrackCommand.next.rawValue=="next track" else{return false}
    if let free=metrics.availableBytes {guard free>=0 else{return false}}
    let pixelLabel=PixelMenuClock.label(Date())
    guard !state.sideClock && state.allSpaces && !state.menuClock && !state.showMusic,
          pixelLabel.count==8, pixelLabel.allSatisfy({PixelMenuClock.glyphs[$0] != nil}),
          PixelMenuClock.glyphs.count==13,PixelMenuClock.glyphs.values.allSatisfy({$0.count==7 && $0.allSatisfy({$0.count==3 || $0.count==5})}),
          PixelMenuClock.columns("00:00")>0,PixelMenuClock.image(pixelLabel).isTemplate,
          let bitmap=PixelMenuClock.image("12:34:56").representations.first as? NSBitmapImageRep,
          bitmap.pixelsHigh==32,bitmap.pixelsWide>0,
          bitmap.colorAt(x:3+3*2,y:5)?.alphaComponent==1,
          bitmap.colorAt(x:0,y:0)?.alphaComponent==0 else { return false }
    let playing = MusicReading.parse(state:"playing",name:"Test track",artist:"Test artist",position:30,duration:120)
    let stopped = MusicReading.parse(state:"stopped",name:"old track",artist:"old artist",position:-1,duration:-1)
    let repeatSample=MusicReading.parse(state:"paused",name:"Track with quote",artist:"Artist",position:250,duration:120,trackID:"AB12",shuffle:1,repeatText:"one")
    let changed=MusicReading.parse(state:"playing",name:"Track with quote",artist:"Artist",position:0,duration:120,trackID:"AB13")
    let seekBody=MusicRemote.seekBody(.absolute(400),expected:repeatSample)
    let relativeBody=MusicRemote.seekBody(.relative(-15),expected:repeatSample)
    guard repeatSample.position==120 && repeatSample.seekable && repeatSample.shuffleEnabled==true && repeatSample.repeatMode == .one && repeatSample.repeatMode?.next == .off,
          !repeatSample.sameTrack(as:changed), SeekRequest.bounded(-5,duration:120)==0,SeekRequest.bounded(130,duration:120)==120,
          SeekRequest.bounded(Double.nan,duration:120)==nil, SeekRequest.bounded(1,duration:0)==nil,
          seekBody?.contains("set requestedPosition to 120")==true,seekBody?.contains("persistent ID of current track")==true,seekBody?.contains("set player position to requestedPosition")==true,
          relativeBody?.contains("(player position as real) + (-15)")==true,MusicRemote.seekBody(.relative(999),expected:repeatSample)==nil,MusicRemote.seekBody(.absolute(10),expected:stopped)==nil,
          IslandState.formatMediaTime(61)=="1:01",IslandState.formatMediaTime(3661)=="1:01:01" else{return false}
    state.music=playing;state.eventText="";guard state.liveActivity == .music else{return false}
    guard state.liveActivity == .music && state.liveProgress == 0.25 else{return false}
    state.focusDeadline=Date().addingTimeInterval(300);guard state.liveActivity == .timer else{return false}
    state.signal("Synthetic event");guard state.liveActivity == .event && state.history.first?.text=="Synthetic event",state.eventPulse == !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else{return false}
    state.focusDeadline=nil;state.eventText=""
    guard playing.playing && playing.progress == 0.25 && !stopped.playing && stopped.name.isEmpty,
          NetworkState.from(.satisfied) == .connected && NetworkState.from(.unsatisfied) == .offline else { return false }
    let visible = CGRect(x:0,y:0,width:1440,height:860)
    let frame = CGRect(x:0,y:0,width:1440,height:900)
    let compact = IslandGeometry.frames(visible:visible,frame:frame,menuSafeTop:38,expanded:false)
    let expanded = IslandGeometry.frames(visible:visible,frame:frame,menuSafeTop:38,expanded:true)
    let pulse = IslandGeometry.frames(visible:visible,frame:frame,menuSafeTop:38,expanded:false,pulse:1)
    let expandedPulse = IslandGeometry.frames(visible:visible,frame:frame,menuSafeTop:38,expanded:true,pulse:1)
    let withWaves=IslandGeometry.frames(visible:visible,frame:frame,menuSafeTop:38,expanded:false,waveVisible:true)
    let notch=NotchAnchor.center(frame:frame,topInset:38,left:CGRect(x:0,y:862,width:620,height:38),right:CGRect(x:820,y:862,width:620,height:38))
    let attached=IslandGeometry.frames(visible:visible,frame:frame,menuSafeTop:38,expanded:false,notchCenter:notch)
    let fixtureGap=NotchAnchor.gap(frame:frame,topInset:38,left:CGRect(x:0,y:862,width:620,height:38),right:CGRect(x:820,y:862,width:620,height:38))
    let fixtureBridge=NotchAnchor.bridge(gap:fixtureGap,island:attached.island)
    let actualScreen=CGRect(x:0,y:0,width:1352,height:878)
    let actualVisible=CGRect(x:0,y:56,width:1352,height:793)
    let actualGap=NotchAnchor.gap(frame:actualScreen,topInset:28.5,left:CGRect(x:0,y:849.5,width:593.5,height:28.5),right:CGRect(x:758.5,y:849.5,width:593.5,height:28.5))
    let actualIsland=IslandGeometry.frames(visible:actualVisible,frame:actualScreen,menuSafeTop:28.5,expanded:false,notchCenter:actualGap?.midX).island
    let actualBridge=NotchAnchor.bridge(gap:actualGap,island:actualIsland)
    let attachedExpanded=IslandGeometry.frames(visible:visible,frame:frame,menuSafeTop:38,expanded:true,waveVisible:true,notchCenter:notch)
    let secondary=CGRect(x:1440,y:100,width:1920,height:1080)
    let secondaryVisible=CGRect(x:1440,y:100,width:1920,height:1050)
    let detached=IslandGeometry.frames(visible:secondaryVisible,frame:secondary,menuSafeTop:0,expanded:false)
    var energyHistory=RetroEnergyHistory()
    guard energyHistory.padded.count==21,energyHistory.padded.allSatisfy({$0==0}),
          RetroEnergyHistory.height(0)==0,RetroEnergyHistory.height(1)==14,RetroEnergyHistory.height(0.5).truncatingRemainder(dividingBy:2)==0,
          RetroEnergyHistory.clamp(Double.nan)==0 else{return false}
    for i in 0..<40 {energyHistory.append(Double(i)/40)}
    guard energyHistory.values.count==21,energyHistory.padded.count==21,energyHistory.values.first==19.0/40,energyHistory.values.last==39.0/40 else{return false}
    energyHistory.clear()
    guard energyHistory.values.isEmpty,energyHistory.padded.allSatisfy({$0==0}),
          notch==720,NotchAnchor.center(frame:secondary,topInset:0,left:.zero,right:.zero)==nil,
          let fixtureGap,let fixtureBridge,let actualGap,let actualBridge,
          fixtureBridge.minX>fixtureGap.minX,fixtureBridge.maxX<fixtureGap.maxX,fixtureBridge.maxY==fixtureGap.maxY,
          actualBridge.minX>actualGap.minX,actualBridge.maxX<actualGap.maxX,actualBridge.minY<actualIsland.maxY,actualBridge.maxY==actualGap.maxY,
          NotchAnchor.bridge(gap:nil,island:detached.island)==nil,
          attached.island.maxY==min(visible.maxY,frame.maxY-38),attached.island.midX==720,
          attached.island.height==28,attached.island.width<compact.island.width,
          IslandGeometry.frames(visible:visible,frame:frame,menuSafeTop:38,expanded:false,mediaPlaying:true,notchCenter:notch).island.height>attached.island.height,
          attachedExpanded.island.maxY==attached.island.maxY,attachedExpanded.island.midX==attached.island.midX,
          attached.island.maxY<=visible.maxY,detached.island.midX==secondaryVisible.midX,detached.island.maxY==secondaryVisible.maxY-8,
          !state.rhythmSignal,RetroEnergyHistory.clamp(-1)==0,RetroEnergyHistory.clamp(0.6)==0.6,RetroEnergyHistory.clamp(2)==1,RetroEnergyHistory.clamp(Double.nan)==0,
          withWaves.island.height==compact.island.height+18,withWaves.island.width==compact.island.width,
          withWaves.island.midX==compact.island.midX,withWaves.island.maxY==compact.island.maxY,
          pulse.island.width>compact.island.width,pulse.island.height>compact.island.height,
          pulse.island.midX==compact.island.midX,pulse.island.maxY==compact.island.maxY,
          expandedPulse.island==expanded.island,
          compact.island.maxY <= visible.maxY,
          expanded.island.maxY == compact.island.maxY,
          expanded.island.height > compact.island.height,
          expanded.island.midX == compact.island.midX,
          compact.sideFits,
          state.week().count == 7,
          !state.time().isEmpty,
          !state.dateLabel().isEmpty else { return false }
    state.toggleFocus()
    guard state.focusRunning && state.focusSeconds >= 299 else { return false }
    state.toggleFocus()
    guard !state.focusRunning && state.focusSeconds == 300 else { return false }
    state.togglePin()
    guard state.expanded && state.pinned else { return false }
    state.collapse()
    guard !state.expanded && !state.pinned else { return false }
    state.allSpaces = true
    state.sideClock = false
    if let p = state.battery.percent { guard (0...100).contains(p) else { return false } }
    let narrow = IslandGeometry.frames(visible:CGRect(x:0,y:0,width:420,height:720),frame:CGRect(x:0,y:0,width:420,height:760),menuSafeTop:38,expanded:true)
    guard !narrow.sideFits else { return false }
    // Independent throwaway preference suite: verify user toggles survive a fresh model.
    let suiteName = "local.macintosh.island.selftest.\(UUID().uuidString)"
    guard let prefs = UserDefaults(suiteName: suiteName) else { return false }
    defer { prefs.removePersistentDomain(forName: suiteName) }
    let first = IslandState(startClock:false, preferences:prefs)
    guard !first.sideClock && first.allSpaces && !first.menuClock else { return false }
    first.sideClock = false; first.allSpaces = false; first.menuClock=false
    let reopened = IslandState(startClock:false, preferences:prefs)
    guard !reopened.sideClock && !reopened.allSpaces && !reopened.menuClock else { return false }
    reopened.sideClock = true; reopened.allSpaces = true; reopened.menuClock=true
    let again = IslandState(startClock:false, preferences:prefs)
    guard again.sideClock && again.allSpaces && again.menuClock else { return false }
    // Synthetic consent restoration without starting clock, media query, or tap.
    prefs.set(true,forKey:"autoMusicRhythmConsent")
    let consent=IslandState(startClock:false,preferences:prefs)
    guard consent.rhythmEnabled,consent.showMusic,!consent.rhythmOn else{return false}
    consent.stopRhythm()
    guard !prefs.bool(forKey:"autoMusicRhythmConsent"),!consent.rhythmEnabled else{return false}
    print("PASS: safe anchored layouts, no side-clock overlap, pin/collapse state, synthetic hover exit hysteresis, true centered date/time equal side-lane geometry, aggregate CPU tick delta and thermal status, seven-day calendar, time/date, power range, timer start/stop, synthetic Music metadata/progress (no live read), synthetic volume/mute/route/power/network/display transitions and coalesced icon events, optimization metrics, whitelisted Music command and synthetic seek bounds/stale track/repeat/shuffle, activity priority and history, safe System Care quick-action candidate paths, original pixel menu clock glyphs and preference, synthetic local rhythm energy/onset and silence expiry, five mocked HAL teardown prefixes, automatic playback-only opt-in policy and consent restore/clear (no capture), anchored smooth event pulse, separate bounded 21-scalar retro pixel-bar history, isolated visual updates and identical-frame suppression and safe notch/secondary-display anchors and center-gap full-height click-through bridge and tucked idle geometry, optional duplicate clocks default OFF, explicit settings retained across model reinitialization in private test preferences.")
    return true
}
if CommandLine.arguments.contains("--self-test") {
    exit(selfTest() ? 0 : 1)
}
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
