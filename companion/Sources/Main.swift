import AppKit
import SwiftUI
import Combine
import CoreAudio
import Network
import IOKit.ps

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

struct MusicReading {
    enum Availability { case off, notRunning, waiting, playing, paused, stopped, denied, unavailable }
    var availability: Availability
    var name = ""
    var artist = ""
    var position: Int? = nil
    var duration: Int? = nil
    var playing: Bool { availability == .playing && !name.isEmpty }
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
    static func parse(state: String, name: String, artist: String, position: Int, duration: Int) -> MusicReading {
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
        return MusicReading(availability:status,name:visibleName,artist:visibleArtist,
                            position:position >= 0 ? position : nil,duration:duration > 0 ? duration : nil)
    }
    static func sample() -> MusicReading {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.Music").isEmpty else {
            return MusicReading(availability:.notRunning)
        }
        let code = """
        if application id "com.apple.Music" is not running then return {"notrunning", "", "", -1, -1}
        tell application id "com.apple.Music"
            set stateText to (player state as text)
            set trackName to ""
            set artistName to ""
            set currentPosition to -1
            set trackLength to -1
            if stateText is "playing" or stateText is "paused" then
                try
                    set trackName to (name of current track as text)
                    set artistName to (artist of current track as text)
                    set currentPosition to (player position as integer)
                    set trackLength to (duration of current track as integer)
                end try
            end if
            return {stateText, trackName, artistName, currentPosition, trackLength}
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
        guard descriptor.numberOfItems >= 5 else { return MusicReading(availability:.unavailable) }
        return parse(state: descriptor.atIndex(1)?.stringValue ?? "",
                     name: descriptor.atIndex(2)?.stringValue ?? "",
                     artist: descriptor.atIndex(3)?.stringValue ?? "",
                     position: Int(descriptor.atIndex(4)?.int32Value ?? -1),
                     duration: Int(descriptor.atIndex(5)?.int32Value ?? -1))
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
    // Whitelist only; never construct commands from user data or invoke automatically.
    static func send(_ command:TrackCommand)->Bool {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.Music").isEmpty else{return false}
        let source="""
        if application id "com.apple.Music" is not running then return false
        tell application id "com.apple.Music"
            \(command.rawValue)
        end tell
        return true
        """
        guard let script=NSAppleScript(source:source) else{return false}
        var error:NSDictionary?
        let result=script.executeAndReturnError(&error)
        return error == nil && result.booleanValue
    }
}
enum ToolTarget: String, CaseIterable, Identifiable {
    case health, wb, studio, island
    var id: String { rawValue }
    var title: String {
        switch self {
        case .health: return "Health"
        case .wb: return "WB кабинет"
        case .studio: return "Studio"
        case .island: return "Island"
        }
    }
    var symbol: String {
        switch self {
        case .health: return "heart.text.square"
        case .wb: return "shippingbox"
        case .studio: return "paintpalette"
        case .island: return "capsule"
        }
    }
    var subtitle: String {
        switch self {
        case .health: return "Открыть программу"
        case .wb: return "Личный кабинет"
        case .studio: return "Рабочая студия"
        case .island: return "Панель времени"
        }
    }
}
struct AppLocator {
    var workspace: URL
    var documents: URL
    static var defaultWorkspace: URL {
        let folder = Bundle.main.bundleURL.deletingLastPathComponent()
        if folder.lastPathComponent == "companion" {
            return folder.deletingLastPathComponent()
        }
        return defaultDocuments.appendingPathComponent("Macintosh Setup",isDirectory:true)
    }
    static var defaultDocuments: URL {
        let home = FileManager.default.homeDirectoryForCurrentUser
        return FileManager.default.urls(for:.documentDirectory,in:.userDomainMask).first ?? home.appendingPathComponent("Documents")
    }
    static let sellerURL = URL(string:"https://seller.wildberries.ru/card-main/all-goods")!
    func candidates(_ target:ToolTarget) -> [URL] {
        switch target {
        case .health: return [workspace.appendingPathComponent("health/Macintosh Health.app"),
                              documents.appendingPathComponent("Macintosh Health/Macintosh Health.app")]
        case .studio: return [workspace.appendingPathComponent("studio/Macintosh Studio Native.app"),
                              workspace.appendingPathComponent("Macintosh Studio Native/Macintosh Studio Native.app")]
        case .island: return [workspace.appendingPathComponent("island/Macintosh Island.app"),
                              workspace.appendingPathComponent("Macintosh Island/Macintosh Island.app")]
        case .wb: return []
        }
    }
    func app(_ target:ToolTarget) -> URL? {
        let identifier:String
        switch target {
        case .health: identifier="local.macintosh.health.publicjournal"
        case .studio: identifier="local.pixelstudio.public"
        case .island: identifier="local.macintosh.island.public"
        case .wb: return nil
        }
        return candidates(target).first { $0.pathExtension == "app" && FileManager.default.fileExists(atPath:$0.path) && Bundle(url:$0)?.bundleIdentifier == identifier }
    }
    var artCandidates: [URL] {
        // User-authorized local artwork only. No image bytes are included in this project.
        [workspace.appendingPathComponent("Companion.png")]
    }
    func art() -> NSImage? {
        for u in artCandidates {
            if FileManager.default.fileExists(atPath:u.path), let image = NSImage(contentsOf:u) { return image }
        }
        return nil
    }
}
final class CompanionState: ObservableObject {
    @Published var now = Date()
    @Published var deadline: Date?
    @Published var floating = false {
        didSet { preferences?.set(floating,forKey:"floatingCompanion") }
    }
    @Published var desktopMascot=true {
        didSet {preferences?.set(desktopMascot,forKey:"desktopMascot")}
    }
    @Published var availability: [ToolTarget:Bool] = [:]
    @Published var art: NSImage?
    @Published var message = "Готов к работе"
    @Published var eventText = ""
    @Published var eventPulse = false
    @Published var showMusic = false {
        didSet {
            generation += 1; musicDenied=false; lastMedia = .distantPast
            if showMusic { music=MusicReading(availability:.waiting); refreshMedia() }
            else { music=MusicReading(availability:.off) }
        }
    }
    @Published var music=MusicReading(availability:.off)
    @Published var output=OutputAudio(device:nil,name:"Звуковой выход",volume:nil,adjustable:false)
    @Published var volumeDraft:Double=0.5
    @Published var battery = PowerStatus.sample()
    @Published var network:NetworkState = .unknown
    private var pathMonitor:NWPathMonitor?
    private var eventToken=0
    private var lastMedia=Date.distantPast
    private var lastPower=Date()
    private var generation=0
    private var musicDenied=false
    private var mediaBusy=false
    private let mediaQueue=DispatchQueue(label:"local.happymac.companion.media",qos:.utility)
    @Published private(set) var hasLocalArt = false
    private var locator: AppLocator
    private let preferences:UserDefaults?
    private var timer:Timer?
    var hide:()->Void = {}
    var quit:()->Void = {}
    init(startClock:Bool=true, preferences:UserDefaults? = .standard, testWorkspace:URL? = nil, loadArt:Bool = true) {
        self.preferences = preferences
        let storedWorkspace = preferences?.string(forKey:"workspacePath").map { URL(fileURLWithPath:$0,isDirectory:true) }
        locator = AppLocator(workspace:testWorkspace ?? storedWorkspace ?? AppLocator.defaultWorkspace,documents:AppLocator.defaultDocuments)
        floating = preferences?.object(forKey:"floatingCompanion") as? Bool ?? false
        desktopMascot=preferences?.object(forKey:"desktopMascot") as? Bool ?? true
        refresh(loadArt:loadArt)
        if startClock {
            let t=Timer(timeInterval:1,repeats:true) { [weak self] _ in
                guard let self else { return }
                let wasRunning=self.running
                self.now=Date()
                if wasRunning && !self.running { self.signal("Таймер завершён") }
                if self.showMusic && self.now.timeIntervalSince(self.lastMedia)>=4 {self.refreshMedia()}
                if self.now.timeIntervalSince(self.lastPower)>=30 {
                    self.lastPower=self.now
                    let next=PowerStatus.sample()
                    if self.battery.percent != nil && next.percent != nil && self.battery.charging != next.charging {self.signal(next.charging ? "Зарядка подключена" : "Зарядка отключена")}
                    self.battery=next
                }
            }
            RunLoop.main.add(t,forMode:.common); timer=t
            let monitor=NWPathMonitor()
            monitor.pathUpdateHandler={ [weak self] path in
                let next=NetworkState.from(path.status)
                DispatchQueue.main.async {
                    guard let self else{return}
                    if self.network != .unknown && self.network != next {self.signal(next.label)}
                    self.network=next
                }
            }
            monitor.start(queue:DispatchQueue(label:"local.happymac.companion.network"));pathMonitor=monitor
        }
    }
    deinit { timer?.invalidate();pathMonitor?.cancel() }
    func signal(_ text:String) {
        eventToken += 1;let token=eventToken
        eventText=text
        eventPulse = !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        DispatchQueue.main.asyncAfter(deadline:.now()+0.55) { [weak self] in if self?.eventToken==token {self?.eventPulse=false} }
        DispatchQueue.main.asyncAfter(deadline:.now()+4) { [weak self] in if self?.eventToken==token {self?.eventText=""} }
    }
    func refreshMedia() {
        guard showMusic else{return}
        lastMedia=Date()
        let current=OutputAudio.sample()
        if output.device != current.device {volumeDraft=Double(current.volume ?? 0.5);if output.device != nil {signal("Звуковой выход изменился")}}
        output=current
        guard !mediaBusy && !musicDenied else{return}
        guard !NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.Music").isEmpty else {music=MusicReading(availability:.notRunning);return}
        mediaBusy=true;let token=generation
        mediaQueue.async { [weak self] in
            let result=MusicReading.sample()
            DispatchQueue.main.async {
                guard let self else{return};self.mediaBusy=false
                guard self.showMusic && self.generation==token else{return}
                self.musicDenied=result.availability == .denied
                if self.music.availability != .waiting && (result.availability != self.music.availability || result.name != self.music.name) {self.signal(result.playing ? "Музыка воспроизводится" : result.label)}
                self.music=result
            }
        }
    }
    func controlMusic(_ command:TrackCommand) {
        guard showMusic && !musicDenied && !mediaBusy else{return}
        mediaBusy=true;let token=generation
        mediaQueue.async { [weak self] in
            let ok=MusicRemote.send(command)
            DispatchQueue.main.async {
                guard let self else{return};self.mediaBusy=false
                guard self.showMusic && self.generation==token else{return}
                self.signal(ok ? "Команда Музыке отправлена" : "Команда недоступна")
                self.refreshMedia()
            }
        }
    }
    func applyVolume() {
        guard showMusic,output.adjustable else{return}
        signal(OutputAudio.apply(volumeDraft,to:output.device) ? "Громкость задана" : "Выход изменился или недоступен")
        let next=OutputAudio.sample();output=next;volumeDraft=Double(next.volume ?? 0.5)
    }
    func refresh(loadArt:Bool=true) {
        availability=Dictionary(uniqueKeysWithValues:ToolTarget.allCases.map { ($0,$0 == .wb || locator.app($0) != nil) })
        if loadArt {
            art=locator.art(); hasLocalArt = art != nil
        }
    }
    func time()->String {
        let f=DateFormatter(); f.locale=Locale(identifier:"ru_RU");f.dateFormat="HH:mm"
        return f.string(from:now)
    }
    var remaining:Int { guard let deadline else { return 300 }; return max(0,Int(ceil(deadline.timeIntervalSince(now)))) }
    var running:Bool { deadline != nil && remaining > 0 }
    var elapsed:Double { Double(300-remaining)/300 }
    var countdown:String { String(format:"%02d:%02d",remaining/60,remaining%60) }
    func toggleTimer() {
        now=Date()
        if running { deadline=nil;message="Таймер остановлен"; signal("Таймер остановлен") }
        else { deadline=now.addingTimeInterval(300);message="Таймер на пять минут"; signal("Таймер запущен") }
    }
    func chooseWorkspace() {
        let panel=NSOpenPanel()
        panel.canChooseDirectories=true; panel.canChooseFiles=false
        panel.allowsMultipleSelection=false; panel.prompt="Выбрать"
        panel.message="Выберите папку с вашими приложениями Macintosh и изображением компаньона."
        panel.directoryURL=locator.workspace
        panel.begin { [weak self] answer in
            guard let self,answer == .OK,let url=panel.url else { return }
            self.locator.workspace=url
            self.preferences?.set(url.path,forKey:"workspacePath")
            self.refresh()
            self.message="Папка обновлена"
        }
    }
    func open(_ target:ToolTarget) {
        // This method is reached by an explicit user button/menu action only.
        if target == .wb {
            message=NSWorkspace.shared.open(AppLocator.sellerURL) ? "Открываю кабинет WB" : "Браузер не открылся"
            return
        }
        if target == .island,let running=NSRunningApplication.runningApplications(withBundleIdentifier:"local.macintosh.island.public").first(where:{!$0.isTerminated}) {
            _=running.activate(options:[])
            message="Macintosh Island уже открыт"
            return
        }
        guard let app=locator.app(target) else {
            message="Программа не найдена. Проверьте папку."
            refresh(loadArt:false); return
        }
        let config=NSWorkspace.OpenConfiguration()
        config.activates=true
        NSWorkspace.shared.openApplication(at:app,configuration:config) { [weak self] application,error in
            DispatchQueue.main.async {
                self?.message=application != nil && error == nil ? "Открыто: \(target.title)" : "Не удалось открыть: \(target.title)"
            }
        }
    }
}
private let graphite=Color(red:0.105,green:0.11,blue:0.115)
private let panel=Color(red:0.155,green:0.16,blue:0.165)
private let ash=Color(red:0.7,green:0.71,blue:0.71)
private let chalk=Color(red:0.95,green:0.95,blue:0.94)

struct BasicPixelMark:View {
    // Generic original tiny placeholder, not a reconstruction of any supplied sprite.
    let bits=[
        "..###########..","..#.........#..","..#.#######.#..",
        "..#.#.#.#.#.#..","..#.#..#..#.#..","..#.#.#.#.#.#..",
        "..#.#.....#.#..","..#.#######.#..","..#.........#..",
        "..#......##.#..","..###########..","....#######...."
    ]
    var body:some View {
        Canvas { context,size in
            let cell=min(size.width/15,size.height/CGFloat(bits.count))
            let x=(size.width-15*cell)/2, y=(size.height-CGFloat(bits.count)*cell)/2
            for (row,line) in bits.enumerated() {
                for (col,pixel) in line.enumerated() where pixel=="#" {
                    context.fill(Path(CGRect(x:x+CGFloat(col)*cell,y:y+CGFloat(row)*cell,width:cell,height:cell)),with:.color(chalk))
                }
            }
        }.accessibilityLabel("Пиксельный значок компьютера")
    }
}
struct CompanionView:View {
    @ObservedObject var state:CompanionState
    @State private var hovered=false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body:some View {
        ScrollView {
        VStack(spacing:12) {
            HStack {
                Text("HAPPY MAC").font(.system(size:12,weight:.heavy,design:.monospaced))
                Spacer()
                Text(state.time()).font(.system(size:16,weight:.semibold,design:.monospaced)).monospacedDigit()
            }
            .foregroundStyle(chalk)
            ZStack {
                RoundedRectangle(cornerRadius:12).fill(panel)
                RoundedRectangle(cornerRadius:12).stroke(ash.opacity(0.35),lineWidth:1)
                if let art=state.art {
                    Image(nsImage:art).resizable().interpolation(.none).scaledToFit()
                        .padding(9).accessibilityLabel("Ваш рисунок Happy Mac")
                } else {
                    BasicPixelMark().frame(width:90,height:86)
                }
            }.frame(width:136,height:130)
             .scaleEffect(reduceMotion ? 1 : (state.eventPulse ? 1.045 : (hovered ? 1.035 : (state.music.playing && Int(state.now.timeIntervalSince1970)%2==0 ? 1.015:1))))
             .offset(y:reduceMotion ? 0 : (state.eventPulse || hovered ? -2:0))
             .animation(reduceMotion ? nil : .spring(response:0.35,dampingFraction:0.72),value:hovered)
             .animation(reduceMotion ? nil : .easeInOut(duration:0.38),value:state.eventPulse)
             .animation(reduceMotion ? nil : .easeInOut(duration:0.55),value:state.now)
             .onHover { hovered=$0 }
            Text(state.eventText.isEmpty ? "Ваш локальный компаньон" : state.eventText).font(.system(size:10,design:.monospaced)).foregroundStyle(ash).id(state.eventText)
            Text("\(state.battery.explanation) · \(state.network.label)").font(.system(size:8,design:.monospaced)).foregroundStyle(ash).lineLimit(1)
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:7) {
                ForEach(ToolTarget.allCases) { target in
                    Button { state.open(target) } label: {
                        VStack(alignment:.leading,spacing:4) {
                            HStack(spacing:5) {
                                Image(systemName:target.symbol).font(.system(size:12,weight:.semibold))
                                Text(target.title).font(.system(size:11,weight:.semibold,design:.monospaced))
                            }
                            Text(state.availability[target] == true ? target.subtitle : "Не найдено")
                                .font(.system(size:8,design:.monospaced)).foregroundStyle(ash)
                        }.frame(maxWidth:.infinity,alignment:.leading).padding(10)
                         .background(panel,in:RoundedRectangle(cornerRadius:8))
                         .overlay(RoundedRectangle(cornerRadius:8).stroke(ash.opacity(0.18),lineWidth:1))
                    }.buttonStyle(.plain)
                     .disabled(state.availability[target] != true)
                     .help(target.subtitle)
                }
            }
            VStack(spacing:5) {
                HStack {
                    Text("ТАЙМЕР").font(.system(size:9,weight:.semibold,design:.monospaced)).foregroundStyle(ash)
                    Text(state.countdown).font(.system(size:20,weight:.bold,design:.monospaced)).monospacedDigit()
                    Spacer()
                    Button(state.running ? "Стоп" : "5 мин") {state.toggleTimer()}.buttonStyle(.bordered).controlSize(.small)
                }
                ProgressView(value:state.elapsed).progressViewStyle(.linear).tint(chalk)
            }.padding(9).background(panel,in:RoundedRectangle(cornerRadius:8))
            Toggle("Музыка и звук",isOn:$state.showMusic).font(.system(size:11,design:.monospaced)).toggleStyle(.switch).controlSize(.small)
                .help("Только при включении: текущая песня в уже открытой Музыке и текущий звуковой выход")
            if state.showMusic {
                VStack(alignment:.leading,spacing:6) {
                    Text(state.music.name.isEmpty ? state.music.label:state.music.name).font(.system(size:11,weight:.semibold,design:.monospaced)).lineLimit(1)
                    if !state.music.artist.isEmpty {Text(state.music.artist).font(.system(size:10,design:.monospaced)).foregroundStyle(ash).lineLimit(1)}
                    if let progress=state.music.progress {ProgressView(value:progress).tint(chalk)}
                    HStack {
                        Button {state.controlMusic(.previous)} label:{Image(systemName:"backward.fill")}.help("Предыдущий трек")
                        Button {state.controlMusic(.playPause)} label:{Image(systemName:state.music.playing ? "pause.fill":"play.fill")}.help("Воспроизвести / пауза")
                        Button {state.controlMusic(.next)} label:{Image(systemName:"forward.fill")}.help("Следующий трек")
                        Spacer()
                    }.disabled(state.music.availability == .off || state.music.availability == .notRunning || state.music.availability == .denied || state.music.availability == .unavailable || state.music.availability == .waiting)
                    Text(state.output.name).font(.system(size:10,design:.monospaced)).foregroundStyle(ash).lineLimit(1)
                    if state.output.adjustable {
                        HStack {
                            Slider(value:$state.volumeDraft,in:0...1).tint(chalk).accessibilityLabel("Предлагаемая громкость")
                            Button("Применить") {state.applyVolume()}.controlSize(.small)
                        }
                    }
                    Button("Настройки звука") {OutputAudio.openSoundSettings()}.buttonStyle(.plain)
                        .font(.system(size:10,design:.monospaced)).help("Открыть Системные настройки; выберите Звук")
                    Text("Пульсация статуса, не анализ ритма").font(.system(size:8,design:.monospaced)).foregroundStyle(ash)
                }.padding(9).background(panel,in:RoundedRectangle(cornerRadius:8))
            }
            Toggle("Питомец на рабочем столе",isOn:$state.desktopMascot).font(.system(size:11,design:.monospaced)).toggleStyle(.switch).controlSize(.small)
            Toggle("Плавающее окно управления",isOn:$state.floating).font(.system(size:11,design:.monospaced)).toggleStyle(.switch).controlSize(.small)
            HStack(spacing:5) {
                Button("Папка") { state.chooseWorkspace() }.buttonStyle(.plain).help("Выбрать папку с приложениями")
                Button("Обновить") { state.refresh();state.message="Список обновлён" }.buttonStyle(.plain)
                Spacer()
                Button("Скрыть",action:state.hide).buttonStyle(.plain)
                Button("Закрыть",action:state.quit).buttonStyle(.plain).foregroundStyle(chalk)
            }.font(.system(size:10,weight:.medium,design:.monospaced))
            Text(state.message).font(.system(size:9,design:.monospaced)).foregroundStyle(ash).lineLimit(1)
        }.padding(15)
         .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
         .foregroundStyle(chalk)
        }.background(graphite)
    }
}
enum MascotPlacement {
    static func frame(visible:CGRect)->CGRect {
        let w=min(112,max(40,visible.width-24)),h=min(122,max(40,visible.height-24))
        return CGRect(x:visible.minX+12,y:visible.minY+12,width:w,height:h)
    }
}
struct DesktopMascotView:View {
    let art:NSImage?
    let openControls:()->Void
    let hideMascot:()->Void
    let quit:()->Void
    @State private var hovered=false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body:some View {
        Button(action:openControls) {
            Group {
                if let art {
                    Image(nsImage:art).resizable().interpolation(.none).scaledToFit()
                } else {
                    BasicPixelMark().frame(width:64,height:64)
                }
            }.padding(3).frame(maxWidth:.infinity,maxHeight:.infinity)
             .offset(y:reduceMotion || !hovered ? 0:-2)
             .scaleEffect(reduceMotion || !hovered ? 1:1.025)
             .contentShape(Rectangle())
        }.buttonStyle(.plain)
         .frame(maxWidth:.infinity,maxHeight:.infinity)
         .background(Color.clear)
         .help("Happy Mac · нажмите для управления")
         .accessibilityLabel("Питомец Happy Mac, открыть управление")
         .onHover {hovered=$0}
         .animation(reduceMotion ? nil : .spring(response:0.35,dampingFraction:0.80),value:hovered)
         .contextMenu {
             Button("Открыть управление",action:openControls)
             Button("Скрыть питомца",action:hideMascot)
             Button("Завершить Happy Mac",action:quit)
         }
    }
}
final class AppDelegate:NSObject,NSApplicationDelegate,NSWindowDelegate {
    private let state=CompanionState()
    private var window:NSWindow?
    private var observations=Set<AnyCancellable>()
    private var mascot:NSPanel?
    private var screenObserver:NSObjectProtocol?
    private var mascotMenuItem:NSMenuItem?
    func applicationDidFinishLaunching(_ notification:Notification) {
        NSApp.setActivationPolicy(.regular)
        let menuBar=NSMenu();let appItem=NSMenuItem();menuBar.addItem(appItem)
        let menu=NSMenu(title:"Happy Mac Companion")
        let showItem=NSMenuItem(title:"Показать окно",action:#selector(show(_:)),keyEquivalent:"1");showItem.target=self;menu.addItem(showItem)
        let hideItem=NSMenuItem(title:"Скрыть окно",action:#selector(hide(_:)),keyEquivalent:"h");hideItem.target=self;menu.addItem(hideItem)
        let petItem=NSMenuItem(title:"Питомец на рабочем столе",action:#selector(toggleMascot(_:)),keyEquivalent:"2");petItem.target=self;menu.addItem(petItem);mascotMenuItem=petItem
        menu.addItem(.separator());menu.addItem(withTitle:"Завершить Happy Mac Companion",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"q")
        appItem.submenu=menu;NSApp.mainMenu=menuBar
        let window=NSWindow(contentRect:NSRect(x:0,y:0,width:326,height:535),styleMask:[.titled,.closable,.miniaturizable],backing:.buffered,defer:false)
        window.title="Happy Mac Companion"
        window.backgroundColor=NSColor(calibratedWhite:0.105,alpha:1)
        window.titlebarAppearsTransparent=true
        window.appearance=NSAppearance(named:.darkAqua)
        window.isReleasedWhenClosed=false
        window.delegate=self
        let host=NSHostingController(rootView:CompanionView(state:state));host.sizingOptions=[]
        window.contentViewController=host
        window.setContentSize(NSSize(width:326,height:535))
        window.level=state.floating ? .floating : .normal
        window.collectionBehavior=[.moveToActiveSpace,.fullScreenNone]
        if let screen=NSScreen.main {
            let v=screen.visibleFrame
            let frame=window.frame
            // Start away from the top-center Island and top-right clock.
            window.setFrameOrigin(NSPoint(x:v.maxX-frame.width-22,y:v.minY+22))
        } else { window.center() }
        self.window=window
        state.hide={ [weak self] in self?.window?.orderOut(nil) }
        state.quit={ NSApp.terminate(nil) }
        state.$floating.receive(on:RunLoop.main).sink { [weak self] enabled in self?.window?.level=enabled ? .floating:.normal }.store(in:&observations)
        let pet=NSPanel(contentRect:NSRect(x:0,y:0,width:112,height:122),styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        pet.isOpaque=false;pet.backgroundColor = .clear
        pet.hasShadow=false;pet.hidesOnDeactivate=false;pet.isReleasedWhenClosed=false
        pet.isFloatingPanel=true;pet.level = .floating
        pet.collectionBehavior=[.canJoinAllSpaces,.fullScreenNone]
        pet.isMovable=false
        mascot=pet
        updateMascotArt(state.art)
        state.$art.dropFirst().receive(on:RunLoop.main).sink{[weak self] art in self?.updateMascotArt(art)}.store(in:&observations)
        state.$desktopMascot.receive(on:RunLoop.main).sink{[weak self] _ in self?.layoutMascot()}.store(in:&observations)
        screenObserver=NotificationCenter.default.addObserver(forName:NSApplication.didChangeScreenParametersNotification,object:nil,queue:.main){[weak self] _ in self?.layoutMascot()}
        layoutMascot()
        if !state.desktopMascot {window.orderFront(nil)}
    }
    private func updateMascotArt(_ art:NSImage?){
        guard let mascot else{return}
        let view=DesktopMascotView(art:art,openControls:{[weak self] in self?.show(nil)},
                                  hideMascot:{[weak self] in self?.state.desktopMascot=false},
                                  quit:{NSApp.terminate(nil)})
        let host=NSHostingController(rootView:view);host.sizingOptions=[]
        mascot.contentViewController=host
    }
    private func layoutMascot(){
        guard let mascot else{return}
        mascotMenuItem?.state=state.desktopMascot ? .on:.off
        if state.desktopMascot,let screen=NSScreen.main ?? NSScreen.screens.first {
            let frame=MascotPlacement.frame(visible:screen.visibleFrame)
            mascot.setFrame(frame,display:true)
            mascot.orderFrontRegardless()
        } else {
            mascot.orderOut(nil)
        }
    }
    @objc func toggleMascot(_ sender:Any?){state.desktopMascot.toggle()}
    @objc func show(_ sender:Any?) {
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
    }
    @objc func hide(_ sender:Any?) {window?.orderOut(nil)}
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows:Bool)->Bool {
        show(nil);return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool {false}
    func applicationWillTerminate(_ note:Notification){
        if let screenObserver {NotificationCenter.default.removeObserver(screenObserver)}
    }
}
func selfTest()->Bool {
    let path=URL(fileURLWithPath:"/nonexistent-companion-test-workspace",isDirectory:true)
    let state=CompanionState(startClock:false,preferences:nil,testWorkspace:path,loadArt:false)
    let visible=CGRect(x:0,y:56,width:1352,height:793)
    let pet=MascotPlacement.frame(visible:visible)
    let secondary=CGRect(x:1352,y:100,width:1024,height:700)
    guard visible.contains(pet),pet.minX==12,pet.minY==68,pet.width==112,pet.height==122,
          secondary.contains(MascotPlacement.frame(visible:secondary)),state.desktopMascot,
          !state.floating && !state.showMusic,state.availability[.wb]==true,state.availability[.studio]==false,state.availability[.island]==false,
          AppLocator.sellerURL.host=="seller.wildberries.ru",AppLocator(workspace:path,documents:path).artCandidates == [path.appendingPathComponent("Companion.png")],state.countdown=="05:00",!state.time().isEmpty else {return false}
    let mock=MusicReading.parse(state:"playing",name:"Test",artist:"Test",position:30,duration:120)
    guard mock.playing && mock.progress==0.25 && TrackCommand.playPause.rawValue=="playpause" else{return false}
    state.toggleTimer()
    guard state.running && state.remaining>=299 else{return false}
    state.toggleTimer()
    guard !state.running && state.remaining==300 else{return false}
    let suite="local.happymac.companion.test.\(UUID().uuidString)"
    guard let prefs=UserDefaults(suiteName:suite) else{return false}
    defer {prefs.removePersistentDomain(forName:suite)}
    let first=CompanionState(startClock:false,preferences:prefs,testWorkspace:path,loadArt:false)
    first.floating=true;first.desktopMascot=false
    let again=CompanionState(startClock:false,preferences:prefs,testWorkspace:path,loadArt:false)
    guard again.floating && !again.desktopMascot else{return false}
    again.desktopMascot=true
    let last=CompanionState(startClock:false,preferences:prefs,testWorkspace:path,loadArt:false)
    guard last.desktopMascot else{return false}
    print("PASS: local clock, 5-minute countdown start/stop, transparent desktop mascot placement/default/persistence, optional floating control-window preference persistence, safe WB route, disabled missing app links; synthetic Music progress and whitelisted command; no app/network launch or volume changes during test.")
    return true
}
if CommandLine.arguments.contains("--self-test") {exit(selfTest() ? 0:1)}
let app=NSApplication.shared;let delegate=AppDelegate();app.delegate=delegate;app.run()
