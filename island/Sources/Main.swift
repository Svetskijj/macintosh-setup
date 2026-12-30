import AppKit
import SwiftUI
import Combine
import QuartzCore
import Network
import IOKit.ps
import CoreAudio
import Darwin

// Only local date and public power-source APIs. No network, input monitoring or permissions.
struct PowerStatus {
    let percent: Int?
    let charging: Bool
    var compactText: String {
        guard let percent else { return "—%" }
        return "\(percent)%"
    }
    var explanation: String {
        guard let percent else { return "Заряд не определён" }
        return charging ? "Зарядка · \(percent)%" : "Батарея · \(percent)%"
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
            let charging = (description[kIOPSIsChargingKey as String] as? NSNumber)?.boolValue ?? false
            return PowerStatus(percent: percent, charging: charging)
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
struct MusicReading {
    enum Availability { case off, notRunning, waiting, playing, paused, stopped, denied, unavailable }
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
struct OutputAudio {
    let device: AudioDeviceID?
    let name: String
    let volume: Float?
    let adjustable: Bool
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
    static func sample() -> OutputAudio {
        guard let device=defaultOutput() else {
            return OutputAudio(device:nil,name:"Звуковой выход не определён",volume:nil,adjustable:false)
        }
        var nameAddress=AudioObjectPropertyAddress(mSelector:kAudioObjectPropertyName,mScope:kAudioObjectPropertyScopeGlobal,mElement:kAudioObjectPropertyElementMain)
        var ref:Unmanaged<CFString>?
        var nameSize=UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        let nameResult=AudioObjectGetPropertyData(device,&nameAddress,0,nil,&nameSize,&ref)
        let name=nameResult == noErr ? (ref?.takeRetainedValue() as String? ?? "Звуковой выход") : "Звуковой выход"
        var address=volumeAddress()
        var scalar:Float32=0;var size=UInt32(MemoryLayout<Float32>.size)
        var canSet:DarwinBoolean=false
        let available=AudioObjectHasProperty(device,&address) && AudioObjectGetPropertyData(device,&address,0,nil,&size,&scalar) == noErr
        let settable=available && AudioObjectIsPropertySettable(device,&address,&canSet) == noErr && canSet.boolValue
        return OutputAudio(device:device,name:name,volume:available ? max(0,min(1,scalar)) : nil,adjustable:settable)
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

struct LocalIslandEvent: Identifiable { let id=UUID(); let when:Date; let text:String }
enum LiveActivity { case event,timer,tracker,music,idle }
enum QuickAction {case wb,health,studio,monitor,systemCare}
enum QuickAppLocation {
    static func root(documents: URL?, islandBundle: URL) -> URL? {
        let folder=islandBundle.deletingLastPathComponent()
        if folder.lastPathComponent=="island" {return folder.deletingLastPathComponent()}
        return documents?.appendingPathComponent("Macintosh Setup",isDirectory:true)
    }
    static func destination(_ target:QuickAction,documents: URL?,islandBundle:URL)->(URL,String)? {
        guard let base=root(documents:documents,islandBundle:islandBundle) else{return nil}
        switch target {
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
    @Published var expanded = false
    @Published var sideClock = true {
        didSet { preferences?.set(sideClock, forKey: "showSideClock") }
    }
    @Published var menuClock = true {
        didSet { preferences?.set(menuClock, forKey:"showPixelMenuClock") }
    }
    @Published var allSpaces = true {
        didSet { preferences?.set(allSpaces, forKey: "showAllSpaces") }
    }
    private let preferences: UserDefaults?
    @Published var pinned = false
    @Published var focusDeadline: Date?
    // Manual, session-only tracker. No external delivery lookup or location.
    @Published var showTracker = false {
        didSet { if showTracker {showOptimization=false;showHistory=false} }
    }
    @Published var showOptimization=false {
        didSet { if showOptimization { showTracker=false;showHistory=false;metrics=OptimizationMetrics.sample();lastMetrics=Date() } }
    }
    @Published var showHistory=false { didSet {if showHistory {showTracker=false;showOptimization=false}} }
    @Published private(set) var history:[LocalIslandEvent]=[]
    @Published var metrics:OptimizationMetrics? = nil
    private var lastMetrics=Date.distantPast
    @Published var eventText=""
    @Published var eventPulse=false
    private var eventToken=0
    @Published var output=OutputAudio(device:nil,name:"Звуковой выход",volume:nil,adjustable:false)
    @Published var volumeDraft:Double=0.5
    @Published var trackerTitle = ""
    @Published var trackerStage = ""
    @Published var trackerProgress: Double = 0
    @Published var trackerMinutes: Int = 30
    @Published var trackerDeadline: Date?
    @Published var network: NetworkState = .unknown
    @Published var music = MusicReading(availability:.off)
    @Published var seekDraft:Double=0
    @Published private(set) var seeking=false
    @Published private(set) var commandPending=false
    private var seekSnapshot:MusicReading?
    private var musicObservedAt=Date()
    @Published var showMusic = false {
        didSet {
            musicGeneration += 1
            musicDenied = false
            lastMusicSample = .distantPast
            if showMusic { music = MusicReading(availability:.waiting); refreshMusic() }
            else { music = MusicReading(availability:.off); cancelSeek() }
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
    private var timer: Timer?
    private var collapseWork: DispatchWorkItem?
    private var lastPowerSample = Date()
    var quit: () -> Void = {}
    
    init(startClock: Bool = true, preferences: UserDefaults? = .standard) {
        self.preferences = preferences
        self.sideClock = preferences?.object(forKey: "showSideClock") as? Bool ?? true
        self.allSpaces = preferences?.object(forKey: "showAllSpaces") as? Bool ?? true
        self.menuClock = preferences?.object(forKey: "showPixelMenuClock") as? Bool ?? true
        if startClock {
            let t = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
                guard let self else { return }
                let oldFocus=self.focusRunning, oldTracker=self.trackerRunning
                self.now = Date()
                if oldFocus && !self.focusRunning {self.signal("Таймер завершён")}
                if oldTracker && !self.trackerRunning {self.signal("Отсчёт завершён")}
                if self.expanded && self.showOptimization && self.now.timeIntervalSince(self.lastMetrics)>=10 {self.lastMetrics=self.now;self.metrics=OptimizationMetrics.sample()}
                if self.showMusic && self.now.timeIntervalSince(self.lastMusicSample) >= (self.expanded ? 2 : 4) {
                    self.refreshMusic()
                }
                if self.now.timeIntervalSince(self.lastPowerSample) >= 30 {
                    self.lastPowerSample = self.now
                    let next=PowerStatus.sample()
                    if self.battery.percent != nil && next.percent != nil && self.battery.charging != next.charging {self.signal(next.charging ? "Зарядка подключена" : "Зарядка отключена")}
                    self.battery = next
                }
            }
            RunLoop.main.add(t, forMode: .common)
            timer = t
            let monitor = NWPathMonitor()
            monitor.pathUpdateHandler = { [weak self] path in
                let state = NetworkState.from(path.status)
                DispatchQueue.main.async { guard let self else{return}; if self.network != .unknown && self.network != state {self.signal(state.label)}; self.network=state }
            }
            monitor.start(queue:DispatchQueue(label:"local.macintosh.island.network-status"))
            pathMonitor = monitor
        }
    }
    deinit { timer?.invalidate(); expandWork?.cancel(); collapseWork?.cancel(); pathMonitor?.cancel() }
    func signal(_ text:String) {
        if history.first?.text != text || Date().timeIntervalSince(history.first?.when ?? .distantPast)>1 {
            history.insert(LocalIslandEvent(when:Date(),text:text),at:0)
            if history.count>8 {history.removeLast(history.count-8)}
        }
        eventToken += 1; let token=eventToken
        eventText=text
        eventPulse = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        DispatchQueue.main.asyncAfter(deadline:.now()+0.55) { [weak self] in if self?.eventToken==token {self?.eventPulse=false} }
        DispatchQueue.main.asyncAfter(deadline:.now()+4) { [weak self] in if self?.eventToken==token {self?.eventText=""} }
    }
    func refreshMusic() {
        guard showMusic else {return}
        lastMusicSample=Date()
        let current=OutputAudio.sample()
        if output.device != current.device {volumeDraft=Double(current.volume ?? 0.5);if output.device != nil {signal("Звуковой выход изменился")}}
        output=current
        guard !musicDenied, !musicQuerying, !commandPending else{return}
        guard !NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.Music").isEmpty else {
            music = MusicReading(availability:.notRunning); cancelSeek(); return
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
                if self.music.availability != .waiting && (result.availability != self.music.availability || result.name != self.music.name) {self.signal(result.playing ? "Музыка воспроизводится" : result.label)}
                if self.seeking,let snapshot=self.seekSnapshot,!snapshot.sameTrack(as:result) {self.cancelSeek();self.signal("Трек изменился: перемотка отменена")}
                self.music = result;self.musicObservedAt=Date()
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
        signal(OutputAudio.apply(volumeDraft,to:output.device) ? "Громкость задана" : "Выход изменился или недоступен")
        let current=OutputAudio.sample();output=current;volumeDraft=Double(current.volume ?? 0.5)
    }
    func time(seconds: Bool = false) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = seconds ? "HH:mm:ss" : "HH:mm"
        return f.string(from: now)
    }
    func dateLabel() -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "EEEE, d MMMM"
        return f.string(from: now)
    }
    func shortDate() -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "d MMM"
        return f.string(from: now)
    }
    func hover(_ inside: Bool) {
        // Only local SwiftUI hover, with hysteresis to avoid resize oscillation.
        expandWork?.cancel(); collapseWork?.cancel()
        hovering = inside
        if inside && !expanded {
            let work = DispatchWorkItem { [weak self] in
                guard let self, self.hovering else { return }
                self.expanded = true
            }
            expandWork = work
            DispatchQueue.main.asyncAfter(deadline: .now()+0.12, execute: work)
        } else if !inside && !pinned && !seeking {
            let work = DispatchWorkItem { [weak self] in
                guard let self, !self.hovering && !self.pinned && !self.seeking else { return }
                self.expanded = false
            }
            collapseWork = work
            DispatchQueue.main.asyncAfter(deadline: .now()+0.28, execute: work)
        }
    }
    func togglePin() {
        expandWork?.cancel(); collapseWork?.cancel()
        pinned.toggle()
        expanded = pinned || hovering
    }
    func collapse() {
        expandWork?.cancel(); collapseWork?.cancel()
        hovering = false
        pinned = false
        expanded = false
    }
    var trackerSeconds: Int {
        guard let trackerDeadline else { return trackerMinutes*60 }
        return max(0,Int(ceil(trackerDeadline.timeIntervalSince(now))))
    }
    var trackerRunning: Bool { trackerDeadline != nil && trackerSeconds > 0 }
    var trackerText: String { String(format:"%02d:%02d:%02d",trackerSeconds/3600,(trackerSeconds/60)%60,trackerSeconds%60) }
    func toggleTrackerCountdown() {
        now = Date()
        if trackerRunning { trackerDeadline = nil;signal("Отсчёт остановлен") }
        else { trackerDeadline = now.addingTimeInterval(Double(trackerMinutes*60));signal("Отсчёт запущен") }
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
        if focusRunning { focusDeadline = nil;signal("Таймер остановлен") }
        else { focusDeadline = now.addingTimeInterval(300);signal("Таймер запущен") }
    }
    var liveActivity:LiveActivity {
        if !eventText.isEmpty {return .event}
        if focusRunning {return .timer}
        if trackerRunning || (!trackerTitle.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty && trackerProgress<100) {return .tracker}
        if music.playing {return .music}
        return .idle
    }
    var liveProgress:Double? {
        switch liveActivity {
        case .timer:return max(0,min(1,focusProgress))
        case .tracker:return max(0,min(1,trackerRunning ? 1-Double(trackerSeconds)/Double(max(1,trackerMinutes*60)) : trackerProgress/100))
        case .music:guard let duration=music.duration,duration>0 else{return nil};return min(1,currentMusicPosition/Double(duration))
        default:return nil
        }
    }
    var activityLabel:String {
        switch liveActivity {
        case .event:return eventText
        case .timer:return focusText
        case .tracker:return trackerRunning ? trackerText : trackerTitle
        case .music:return music.name
        case .idle:return time()
        }
    }
    var activityIcon:String {
        switch liveActivity {
        case .event:return "sparkle"
        case .timer:return "timer"
        case .tracker:return "checklist"
        case .music:return "music.note"
        case .idle:return "clock"
        }
    }
    func openQuick(_ target:QuickAction) {
        if target == .wb { _=NSWorkspace.shared.open(URL(string:"https://seller.wildberries.ru/card-main/all-goods")!);return }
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
        let mondayOffset = (cal.component(.weekday, from: today)+5)%7
        guard let monday = cal.date(byAdding: .day, value: -mondayOffset, to: today) else { return [today] }
        return (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: monday) }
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
struct WeekStrip: View {
    @ObservedObject var state: IslandState
    var body: some View {
        HStack(spacing: 5) {
            ForEach(state.week(), id: \.self) { date in
                let today = Calendar.current.isDate(date, inSameDayAs: state.now)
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
struct IslandView: View {
    @ObservedObject var state: IslandState
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        VStack(spacing: 9) {
            HStack(spacing: 9) {
                PixelFace().frame(width: 20, height: 19)
                    .scaleEffect(reduceMotion ? 1 : (state.eventPulse ? 1.08 : (state.music.playing && Int(state.now.timeIntervalSince1970)%2==0 ? 1.02:1)))
                    .animation(reduceMotion ? nil : .easeInOut(duration:0.36),value:state.eventPulse)
                    .animation(reduceMotion ? nil : .easeInOut(duration:0.55),value:state.now)
                Button(action: state.togglePin) {
                    HStack(spacing: 5) {
                        if !state.expanded && state.liveActivity != .idle {
                            Image(systemName:state.activityIcon).font(.system(size:10))
                            Text(state.activityLabel).font(.system(size:10,weight:.semibold,design:.monospaced)).monospacedDigit().lineLimit(1).truncationMode(.tail).frame(maxWidth:145,alignment:.leading)
                        } else {
                            Text(state.time()).font(.system(size:15,weight:.bold,design:.monospaced)).monospacedDigit()
                        }
                        if state.expanded { Text(state.shortDate()).font(.system(size: 10, weight: .medium, design:.monospaced)).foregroundStyle(ash) }
                    }
                }.buttonStyle(.plain)
                 .accessibilityLabel(state.pinned ? "Открепить панель" : "Закрепить открытую панель")
                 .help("Нажмите, чтобы закрепить / открепить")
                Spacer(minLength: 2)
                TinyBattery(power: state.battery)
                Button { state.expanded ? state.collapse() : state.togglePin() } label: {
                    Image(systemName: state.expanded ? "chevron.up" : "chevron.down")
                        .font(.system(size: 10, weight: .semibold)).foregroundStyle(silver)
                        .frame(width: 19, height: 19)
                }.buttonStyle(.plain).help(state.expanded ? "Свернуть" : "Раскрыть")
                 .accessibilityLabel(state.expanded ? "Свернуть панель" : "Раскрыть панель")
                Button(action: state.quit) {
                    Image(systemName:"xmark").font(.system(size: 10, weight:.semibold)).frame(width: 19,height:19)
                }.buttonStyle(.plain).help("Закрыть Macintosh Island").accessibilityLabel("Закрыть приложение")
            }
            .frame(height: 22)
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
                    }
                    Spacer()
                    Text(state.time(seconds:true)).font(.system(size: 18, weight:.medium, design:.monospaced))
                        .monospacedDigit()
                }
                if !state.eventText.isEmpty {
                    Text(state.eventText).font(.system(size:9,weight:.semibold,design:.monospaced)).frame(maxWidth:.infinity,alignment:.leading).padding(5).background(Color.white.opacity(0.06),in:RoundedRectangle(cornerRadius:5))
                }
                Toggle("История локальных событий",isOn:$state.showHistory).font(.system(size:10,design:.monospaced)).toggleStyle(.switch).controlSize(.mini)
                Toggle("Оптимизация (только показатели)",isOn:$state.showOptimization).font(.system(size:10,design:.monospaced)).toggleStyle(.switch).controlSize(.mini)
                Toggle("Ручное отслеживание", isOn: $state.showTracker).font(.system(size: 10, design:.monospaced))
                    .toggleStyle(.switch).controlSize(.mini)
                    .help("Локальная карточка: вы сами задаёте этап и время. Нет подключения к службам доставки.")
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
                } else if state.showTracker {
                    VStack(alignment:.leading,spacing:6) {
                        Text("РУЧНОЙ РЕЖИМ · БЕЗ ИНТЕГРАЦИЙ").font(.system(size:8,weight:.medium,design:.monospaced)).foregroundStyle(ash)
                        TextField("Название задачи / заказа",text:$state.trackerTitle).textFieldStyle(.roundedBorder).font(.system(size:11,design:.monospaced)).accessibilityLabel("Название")
                        TextField("Текущий этап (введите сами)",text:$state.trackerStage).textFieldStyle(.roundedBorder).font(.system(size:11,design:.monospaced)).accessibilityLabel("Этап").onSubmit {state.signal("Этап обновлён") }
                        HStack(spacing:8) {
                            Text("\(Int(state.trackerProgress.rounded()))%").font(.system(size:11,weight:.semibold,design:.monospaced)).frame(width:33)
                            Slider(value:$state.trackerProgress,in:0...100,step:5,onEditingChanged:{ editing in if !editing {state.signal("Прогресс обновлён")} }).tint(silver).accessibilityLabel("Ручной прогресс")
                        }
                        Stepper("Минут: \(state.trackerMinutes)",value:$state.trackerMinutes,in:5...1440,step:5).font(.system(size:10,design:.monospaced)).disabled(state.trackerRunning)
                        HStack {
                            Text(state.trackerText).font(.system(size:15,weight:.semibold,design:.monospaced)).monospacedDigit()
                            Spacer()
                            Button(state.trackerRunning ? "Сброс" : "Отсчёт") { state.toggleTrackerCountdown() }.buttonStyle(.bordered).controlSize(.small).font(.system(size:10,design:.monospaced))
                        }
                    }.padding(7).background(Color.white.opacity(0.06),in:RoundedRectangle(cornerRadius:7))
                } else {
                WeekStrip(state: state)
                HStack(spacing: 8) {
                    Text("ТАЙМЕР").font(.system(size: 9, weight:.medium, design:.monospaced)).foregroundStyle(ash)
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
                                Slider(value:$state.volumeDraft,in:0...1).tint(silver).accessibilityLabel("Предлагаемая громкость")
                                Button("Применить") {state.applyVolume()}.controlSize(.small)
                            }
                        }
                        Button("Настройки звука") {OutputAudio.openSoundSettings()}.buttonStyle(.plain).font(.system(size:9,design:.monospaced)).help("Системные настройки → Звук")
                        Text("Пульсация статуса, не анализ такта").font(.system(size:8,design:.monospaced)).foregroundStyle(ash)
                    }.padding(7).background(Color.white.opacity(0.06),in:RoundedRectangle(cornerRadius:7))
                }
                }
                HStack(spacing:6) {
                    Button("WB") {state.openQuick(.wb)}.help("Открыть личный кабинет WB")
                    Button("Health") {state.openQuick(.health)}.help("Открыть Macintosh Health, не читать записи")
                    Button("Studio") {state.openQuick(.studio)}.help("Открыть Macintosh Studio")
                    Button("Мониторинг") {state.openQuick(.monitor)}.help("Открыть Мониторинг системы")
                    Button("System Care") {state.openQuick(.systemCare)}.help("Открыть Macintosh System Care — локальная диагностика")
                }.font(.system(size:9,design:.monospaced)).controlSize(.mini)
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
        .background(graphite, in: RoundedRectangle(cornerRadius: state.expanded ? 24 : 20))
        .overlay(RoundedRectangle(cornerRadius: state.expanded ? 17 : 22).stroke(ash.opacity(0.38), lineWidth: 1))
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.32), value: state.expanded)
        .clipShape(RoundedRectangle(cornerRadius: state.expanded ? 24 : 20))
        .onHover { state.hover($0) }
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
struct IslandGeometry {
    static func frames(visible: CGRect, frame: CGRect, menuSafeTop: CGFloat, expanded: Bool, musicOn:Bool = false, mediaPlaying:Bool = false, trackerOn:Bool = false, optimizationOn:Bool = false, eventOn:Bool = false, activityOn:Bool = false, historyOn:Bool = false, progressOn:Bool = false) -> (island: CGRect, clock: CGRect, sideFits: Bool) {
        let safeTop = min(visible.maxY,frame.maxY-menuSafeTop)-8
        let desiredW: CGFloat = expanded ? 390 : ((mediaPlaying || eventOn || activityOn) ? 320 : 242)
        let w = min(desiredW, max(180, visible.width-20))
        let wantedH:CGFloat = expanded ? (historyOn ? 370 : (optimizationOn ? 390 : (trackerOn ? 425 : (musicOn ? 595 : 365)))) : (progressOn ? 48 : (eventOn ? 44 : 40))
        let h=min(wantedH,max(40,visible.height-20))
        let island = CGRect(x:max(visible.minX+6, min(visible.midX-w/2,visible.maxX-w-6)), y:safeTop-h, width:w,height:h)
        let clock = CGRect(x:visible.maxX-112-8, y:safeTop-45,width:112,height:45)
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
        f.dateFormat="dd.MM HH:mm:ss";return f
    }()
    static func label(_ date:Date)->String {formatter.string(from:date)}
    static func columns(_ label:String)->Int {
        max(0,label.reduce(0){$0+(glyphs[$1]?.first?.count ?? 3)+1}-1)
    }
    static func image(_ label:String)->NSImage {
        let scale:CGFloat=1.5
        let width=CGFloat(columns(label))*scale+3
        let result=NSImage(size:NSSize(width:width,height:16),flipped:false) { _ in
            NSColor.black.setFill()
            var column:CGFloat=1.5
            for character in label {
                if let bitmap=glyphs[character] {
                    for (r,line) in bitmap.enumerated() {
                        for (c,pixel) in line.enumerated() where pixel=="1" {
                            NSBezierPath(rect:NSRect(x:column+CGFloat(c)*scale,y:3+CGFloat(6-r)*scale,width:scale,height:scale)).fill()
                        }
                    }
                    column += CGFloat((bitmap.first?.count ?? 3)+1)*scale
                } else {column += 4*scale}
            }
            return true
        }
        result.isTemplate=true
        return result
    }
}
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let state = IslandState()
    private var island: FloatingPanel?
    private var clock: FloatingPanel?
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
        configureStatusItem()
        configurePixelClock()
        state.$now.dropFirst().receive(on:RunLoop.main).sink { [weak self] value in self?.updatePixelClock(value) }.store(in:&cancellables)
        state.$menuClock.dropFirst().receive(on:RunLoop.main).sink { [weak self] _ in self?.configurePixelClock();self?.updateStatusMenu() }.store(in:&cancellables)
        state.$expanded.dropFirst().receive(on:RunLoop.main).sink { [weak self] _ in self?.layout(animated:true) }.store(in:&cancellables)
        state.$showHistory.dropFirst().receive(on:RunLoop.main).sink { [weak self] _ in self?.layout(animated:true) }.store(in:&cancellables)
        state.$focusDeadline.dropFirst().receive(on:RunLoop.main).sink { [weak self] _ in self?.layout(animated:true) }.store(in:&cancellables)
        state.$trackerDeadline.dropFirst().receive(on:RunLoop.main).sink { [weak self] _ in self?.layout(animated:true) }.store(in:&cancellables)
        state.$trackerTitle.map { !$0.isEmpty }.removeDuplicates().dropFirst().receive(on:RunLoop.main).sink { [weak self] _ in self?.layout(animated:true) }.store(in:&cancellables)
        state.$trackerProgress.map { $0>=100 }.removeDuplicates().dropFirst().receive(on:RunLoop.main).sink { [weak self] _ in self?.layout(animated:true) }.store(in:&cancellables)
        state.$showOptimization.dropFirst().receive(on:RunLoop.main).sink { [weak self] _ in self?.layout(animated:true) }.store(in:&cancellables)
        state.$eventText.map { !$0.isEmpty }.removeDuplicates().dropFirst().receive(on:RunLoop.main).sink { [weak self] _ in self?.layout(animated:true) }.store(in:&cancellables)
        state.$showTracker.dropFirst().receive(on:RunLoop.main).sink { [weak self] _ in self?.layout(animated:true) }.store(in:&cancellables)
        state.$showMusic.dropFirst().receive(on:RunLoop.main).sink { [weak self] _ in self?.layout(animated:true) }.store(in:&cancellables)
        state.$music.map { $0.playing }.removeDuplicates().dropFirst().receive(on:RunLoop.main).sink { [weak self] _ in self?.layout(animated:true) }.store(in:&cancellables)
        state.$sideClock.dropFirst().receive(on:RunLoop.main).sink { [weak self] _ in self?.layout(animated:false); self?.updateStatusMenu() }.store(in:&cancellables)
        state.$allSpaces.dropFirst().receive(on:RunLoop.main).sink { [weak self] value in
            guard let self else { return }
            let behavior: NSWindow.CollectionBehavior = value ? [.canJoinAllSpaces,.fullScreenNone] : [.moveToActiveSpace,.fullScreenNone]
            self.island?.collectionBehavior = behavior
            self.clock?.collectionBehavior = behavior
            self.layout(animated:false)
            self.updateStatusMenu()
        }.store(in:&cancellables)
        observers.append(NotificationCenter.default.addObserver(forName:NSApplication.didChangeScreenParametersNotification, object:nil, queue:.main) { [weak self] _ in self?.layout(animated:false) })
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
                let item=NSStatusBar.system.statusItem(withLength:NSStatusItem.variableLength)
                item.autosaveName="MacintoshIslandPixelMenuClock"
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
        }
    }
    private func updatePixelClock(_ date:Date){
        guard state.menuClock,let button=pixelClockItem?.button else{return}
        let label=PixelMenuClock.label(date)
        button.image=PixelMenuClock.image(label)
        button.imagePosition = .imageOnly
        button.toolTip="Пиксельные часы Macintosh · "+label
        button.setAccessibilityLabel("Дата и время "+label)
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
        else { island?.orderOut(nil) }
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
    func layout(animated: Bool) {
        guard let p = island, let c = clock, let screen = p.screen ?? NSScreen.main ?? NSScreen.screens.first else { return }
        let frames = IslandGeometry.frames(visible:screen.visibleFrame, frame:screen.frame,menuSafeTop:screen.safeAreaInsets.top,expanded:state.expanded,musicOn:state.showMusic,mediaPlaying:state.music.playing,trackerOn:state.showTracker,optimizationOn:state.showOptimization,eventOn:!state.eventText.isEmpty,activityOn:state.liveActivity != .idle,historyOn:state.showHistory,progressOn:state.liveProgress != nil)
        if animated && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion {
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.36
                ctx.timingFunction = CAMediaTimingFunction(controlPoints:0.22,0.61,0.36,1.0)
                p.animator().setFrame(frames.island,display:true)
            }
        } else {
            p.setFrame(frames.island,display:true)
        }
        if panelVisible && !p.isVisible { p.orderFrontRegardless() }
        if !panelVisible && p.isVisible { p.orderOut(nil) }
        c.setFrame(frames.clock,display:true)
        if state.sideClock && frames.sideFits {
            c.orderFrontRegardless()
        } else {
            c.orderOut(nil)
        }
    }
    func applicationWillTerminate(_ notification: Notification) {
        if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
        if let pixelClockItem {NSStatusBar.system.removeStatusItem(pixelClockItem)}
        if let workspaceObserver { NSWorkspace.shared.notificationCenter.removeObserver(workspaceObserver) }
        observers.forEach(NotificationCenter.default.removeObserver)
    }
}
func selfTest() -> Bool {
    let state = IslandState(startClock:false, preferences:nil)
    let docs=URL(fileURLWithPath:"/example/Documents")
    let island=URL(fileURLWithPath:"/example/Workspace/island/Macintosh Island.app")
    let moved=URL(fileURLWithPath:"/example/Applications/Macintosh Island.app")
    guard QuickAppLocation.destination(.systemCare,documents:docs,islandBundle:island)?.0.path=="/example/Workspace/system-care/Macintosh System Care.app",
          QuickAppLocation.destination(.systemCare,documents:nil,islandBundle:island)?.1=="local.macintosh.systemcare.public",
          QuickAppLocation.destination(.studio,documents:docs,islandBundle:moved)?.0.path=="/example/Documents/Macintosh Setup/studio/Macintosh Studio Native.app",
          QuickAppLocation.destination(.health,documents:docs,islandBundle:island)?.1=="local.macintosh.health.publicjournal",
          QuickAppLocation.destination(.wb,documents:docs,islandBundle:island)==nil else{return false}
    let metrics=OptimizationMetrics.sample()
    guard metrics.cores>=1 && metrics.physicalMemory>0 && TrackCommand.next.rawValue=="next track" else{return false}
    if let free=metrics.availableBytes {guard free>=0 else{return false}}
    let pixelLabel=PixelMenuClock.label(Date())
    guard state.sideClock && state.allSpaces && state.menuClock && !state.showMusic,
          pixelLabel.count==14, pixelLabel.allSatisfy({PixelMenuClock.glyphs[$0] != nil}),
          PixelMenuClock.glyphs.count==13,PixelMenuClock.glyphs.values.allSatisfy({$0.count==7 && $0.allSatisfy({$0.count==3 || $0.count==5})}),
          PixelMenuClock.columns("00:00")>0,PixelMenuClock.image(pixelLabel).isTemplate else { return false }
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
    state.trackerTitle="Mock task";state.trackerProgress=25;guard state.liveActivity == .tracker && state.liveProgress == 0.25 else{return false}
    state.focusDeadline=Date().addingTimeInterval(300);guard state.liveActivity == .timer else{return false}
    state.signal("Synthetic event");guard state.liveActivity == .event && state.history.first?.text=="Synthetic event" else{return false}
    state.focusDeadline=nil;state.trackerTitle="";state.trackerProgress=0;state.eventText=""
    guard playing.playing && playing.progress == 0.25 && !stopped.playing && stopped.name.isEmpty,
          NetworkState.from(.satisfied) == .connected && NetworkState.from(.unsatisfied) == .offline else { return false }
    let visible = CGRect(x:0,y:0,width:1440,height:860)
    let frame = CGRect(x:0,y:0,width:1440,height:900)
    let compact = IslandGeometry.frames(visible:visible,frame:frame,menuSafeTop:38,expanded:false)
    let expanded = IslandGeometry.frames(visible:visible,frame:frame,menuSafeTop:38,expanded:true)
    guard compact.island.maxY <= visible.maxY,
          expanded.island.maxY == compact.island.maxY,
          expanded.island.height > compact.island.height,
          expanded.island.midX == compact.island.midX,
          compact.sideFits,
          state.week().count == 7,
          !state.time().isEmpty,
          !state.dateLabel().isEmpty else { return false }
    state.trackerProgress = 45; state.trackerMinutes = 15; state.toggleTrackerCountdown()
    guard state.trackerRunning && state.trackerSeconds >= 899 && state.trackerProgress == 45 else { return false }
    state.toggleTrackerCountdown()
    guard !state.trackerRunning && state.trackerSeconds == 900 else { return false }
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
    guard first.sideClock && first.allSpaces && first.menuClock else { return false }
    first.sideClock = false; first.allSpaces = false; first.menuClock=false
    let reopened = IslandState(startClock:false, preferences:prefs)
    guard !reopened.sideClock && !reopened.allSpaces && !reopened.menuClock else { return false }
    reopened.sideClock = true; reopened.allSpaces = true; reopened.menuClock=true
    let again = IslandState(startClock:false, preferences:prefs)
    guard again.sideClock && again.allSpaces && again.menuClock else { return false }
    print("PASS: safe anchored layouts, no side-clock overlap, pin/collapse state, seven-day calendar, time/date, power range, timer start/stop, synthetic Music metadata/progress (no live read), network and event mapping, optimization metrics, whitelisted Music command and synthetic seek bounds/stale track/repeat/shuffle, activity priority and history, safe System Care quick-action candidate paths, original pixel menu clock glyphs and preference, manual tracker countdown start/stop, toggles default ON and retained across model reinitialization in private test preferences.")
    return true
}
if CommandLine.arguments.contains("--self-test") {
    exit(selfTest() ? 0 : 1)
}
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.run()
