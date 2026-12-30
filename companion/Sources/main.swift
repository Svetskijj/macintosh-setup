import AppKit
import SwiftUI
import Combine
import CoreAudio
import Network
import IOKit.ps
import Intents
import CoreServices

struct PowerStatus {
    let percent: Int?
    let charging: Bool
    var onAC: Bool? = nil
    var compactText: String {
        guard let percent else { return "—%" }
        return "\(percent)%"
    }
    var explanation: String {
        guard let percent else { return "Заряд не определён" }
        return charging ? "Зарядка · \(percent)%" : (onAC == true ? "От сети · \(percent)%" : "Батарея · \(percent)%")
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
            let source = description[kIOPSPowerSourceStateKey as String] as? String
            let ac:Bool? = source == (kIOPSACPowerValue as String) ? true : (source == (kIOPSBatteryPowerValue as String) ? false : nil)
            return PowerStatus(percent: percent, charging: charging,onAC:ac)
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
enum ProjectLinkPolicy{
    static func validated(_ raw:String)->URL?{
        guard raw.count<=2000,raw==raw.trimmingCharacters(in:.whitespacesAndNewlines),
              raw.unicodeScalars.allSatisfy({!CharacterSet.controlCharacters.contains($0)}),
              !raw.contains("\\"),let c=URLComponents(string:raw),
              c.scheme=="https",let host=c.host,host.contains("."),c.user==nil,c.password==nil,
              c.port==nil,c.query==nil,c.fragment==nil else{return nil}
        return c.url
    }
    static func folderPath(_ raw:String?)->URL?{
        guard let raw,raw.hasPrefix("/"),raw.count<=4096,
              raw.unicodeScalars.allSatisfy({!CharacterSet.controlCharacters.contains($0)}) else{return nil}
        return URL(fileURLWithPath:raw,isDirectory:true)
    }
}
enum ToolTarget: String, CaseIterable, Identifiable {
    case health, projectLink, studio, island, systemCare, maintenance, workspace, launchers
    var id: String { rawValue }
    var title: String {
        switch self {
        case .health: return "Health"
        case .projectLink: return "Ссылка проекта"
        case .studio: return "Studio"
        case .island: return "Island"
        case .systemCare:return "System Care"
        case .maintenance:return "Maintenance"
        case .workspace:return "Работа"
        case .launchers:return "Macintosh Launchers"
        }
    }
    var symbol: String {
        switch self {
        case .health: return "heart.text.square"
        case .projectLink: return "link"
        case .studio: return "paintpalette"
        case .island: return "capsule"
        case .systemCare:return "wrench.and.screwdriver"
        case .maintenance:return "internaldrive"
        case .workspace:return "folder"
        case .launchers:return "square.grid.2x2"
        }
    }
    var expectedID:String? {
        switch self {
        case .health:return "local.macintosh.health.publicjournal"
        case .studio:return "local.pixelstudio.public"
        case .island:return "local.macintosh.island.public"
        case .systemCare:return "local.macintosh.systemcare.public"
        case .maintenance:return "local.macintosh.maintenance.public"
        default:return nil
        }
    }
    var subtitle: String {
        switch self {
        case .health: return "Открыть программу"
        case .projectLink: return "Открыть выбранную ссылку"
        case .studio: return "Рабочая студия"
        case .island: return "Панель времени"
        case .systemCare:return "Диагностика / открыть предпросмотр"
        case .maintenance:return "Ручное обслуживание"
        case .workspace:return "Выбрать или открыть папку проекта"
        case .launchers:return "Открыть папку ярлыков"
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
    func candidates(_ target:ToolTarget) -> [URL] {
        switch target {
        case .health:return [workspace.appendingPathComponent("health/Macintosh Health.app")]
        case .studio:return [workspace.appendingPathComponent("studio/Macintosh Studio Native.app")]
        case .island:return [workspace.appendingPathComponent("island/Macintosh Island.app")]
        case .systemCare:return [workspace.appendingPathComponent("system-care/Macintosh System Care.app")]
        case .maintenance:return [workspace.appendingPathComponent("maintenance/Macintosh Maintenance.app")]
        case .projectLink,.workspace,.launchers:return []
        }
    }
    func app(_ target:ToolTarget) -> URL? {
        guard let id=target.expectedID else{return nil}
        return candidates(target).first{$0.pathExtension=="app" && FileManager.default.fileExists(atPath:$0.path) && Bundle(url:$0)?.bundleIdentifier==id}
    }
    func folder(_ target:ToolTarget)->URL? {
        let options:[URL]
        switch target {
        case .workspace:return nil // working project is separately and explicitly chosen
        case .launchers:
            let desktop=FileManager.default.urls(for:.desktopDirectory,in:.userDomainMask).first
            options=[desktop?.appendingPathComponent("Macintosh Launchers"),workspace.appendingPathComponent("Macintosh Launchers")].compactMap{$0}
        default:return nil
        }
        return options.first{url in
            var directory:ObjCBool=false
            return FileManager.default.fileExists(atPath:url.path,isDirectory:&directory) && directory.boolValue
        }
    }
    func available(_ target:ToolTarget)->Bool {app(target) != nil || folder(target) != nil}
    var artCandidates:[URL] {
        // Explicit chosen local artwork only, never included in public source.
        [workspace.appendingPathComponent("Companion.png")]
    }
    func art() -> NSImage? {
        for u in artCandidates {
            if FileManager.default.fileExists(atPath:u.path), let image = NSImage(contentsOf:u) { return image }
        }
        return nil
    }
}
enum SessionPreset:Int,CaseIterable,Identifiable,Codable {
    case shortBreak=300, focus=1500, deepWork=3000
    var id:Int {rawValue}
    var title:String {switch self{case .shortBreak:return "Перерыв 5 мин";case .focus:return "Фокус 25 мин";case .deepWork:return "Работа 50 мин"}}
}
enum CompanionReaction:Hashable {case timer,timerDone,power,network,music,musicPlay,musicPause,musicTrack,output,display,trash,other,treat,playWin,brightnessUp,brightnessDown,ownReminder}
enum CompanionToastPolicy {
    // Shared power/network/music already appear on Island; pet-only banner for its own distinct events.
    static func canShowOnMascot(_ reaction:CompanionReaction?)->Bool {
        switch reaction{case .timerDone,.playWin,.treat,.trash,.ownReminder:return true;default:return false}
    }
    static func icon(_ reaction:CompanionReaction?)->String{
        switch reaction{case .timer,.timerDone:return "timer";case .power:return "bolt";case .network:return "wifi";case .music,.musicPlay,.musicPause,.musicTrack:return "music.note";case .output:return "speaker.wave.2";case .display:return "display";case .trash:return "trash";case .treat:return "heart";case .playWin:return "star";case .ownReminder:return "bell";case .brightnessUp,.brightnessDown:return "sun.max";default:return "sparkle"}
    }
}
enum PixelGame {
    static let glyphs=["■","▲","●","◆"]
    static func sequence(_ count:Int)->[Int] {(0..<max(3,min(5,count))).map{_ in Int.random(in:0..<glyphs.count)}}
    static func matches(_ expected:[Int],_ entered:[Int])->Bool {
        entered.count<=expected.count && Array(expected.prefix(entered.count))==entered
    }
}
struct CustomPetScenario:Codable,Identifiable,Equatable {
    let id:UUID
    var name:String
    var routine:PetRoutine
    var timer:SessionPreset?
    static let maxCount=12
    static func cleanName(_ raw:String)->String? {
        let v=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !v.isEmpty,v.count<=32,!v.unicodeScalars.contains(where:{CharacterSet.controlCharacters.contains($0)}) else{return nil}
        return v
    }
    static func decoded(_ data:Data?)->[CustomPetScenario] {
        guard let data,data.count<=8192,let list=try? JSONDecoder().decode([CustomPetScenario].self,from:data),
        list.count<=maxCount,Set(list.map(\.id)).count==list.count,list.allSatisfy({cleanName($0.name)==$0.name}) else{return []}
        return list
    }
}
struct PairGame:Equatable {
    var deck:[Int]=[]
    var revealed:[Int]=[]
    var matched:Set<Int>=[]
    var turns=0
    var completed:Bool {!deck.isEmpty && matched.count==deck.count}
    mutating func begin(deck:[Int]?=nil){self.deck=deck ?? [0,0,1,1,2,2].shuffled();revealed=[];matched=[];turns=0}
    mutating func tap(_ i:Int)->Bool {
        guard deck.indices.contains(i),!matched.contains(i),!revealed.contains(i),!completed else{return false}
        if revealed.count==2{revealed=[]}
        revealed.append(i)
        if revealed.count==2{turns+=1;if deck[revealed[0]]==deck[revealed[1]]{matched.formUnion(revealed);revealed=[]}}
        return completed
    }
    func visible(_ i:Int)->Bool {matched.contains(i)||revealed.contains(i)}
}
final class CompanionState: ObservableObject {
    let seasonal:SeasonalController
    @Published var now = Date()
    @Published var deadline: Date?
    @Published var preset:SessionPreset = .shortBreak {
        didSet {preferences?.set(preset.rawValue,forKey:"petSessionPreset")}
    }
    @Published private(set) var pausedSeconds:Int?
    @Published private(set) var sessionFinished=false
    var sessionActive:Bool {deadline != nil || pausedSeconds != nil}
    var breakActive:Bool {running && preset == .shortBreak}
    var sessionLabel:String {pausedSeconds != nil ? "Пауза" : (sessionFinished ? "Завершено" : (running ? preset.title : "Готов"))}
    @Published var floating = false {
        didSet { preferences?.set(floating,forKey:"floatingCompanion") }
    }
    @Published var desktopMascot=true {
        didSet {preferences?.set(desktopMascot,forKey:"desktopMascot")}
    }
    @Published var manualSleep=false {
        didSet {preferences?.set(manualSleep,forKey:"petManualSleep")}
    }
    @Published private(set) var trainingUntil:Date?
    @Published var manualWorking=false
    @Published private(set) var gamePattern:[Int]=[]
    @Published private(set) var gameEntered:[Int]=[]
    @Published private(set) var gameShowing=false
    @Published private(set) var gameMessage="Запомните рисунок"
    @Published private(set) var gameLevel=3
    @Published private(set) var pairs=PairGame()
    @Published private(set) var routine:PetRoutine?
    @Published private(set) var customScenarios:[CustomPetScenario]=[]
    @Published private(set) var routineLabel=""
    func saveCustom(editing id:UUID?,name:String,routine:PetRoutine,timer:SessionPreset?)->Bool{
        guard let cleaned=CustomPetScenario.cleanName(name) else{return false}
        let entry=CustomPetScenario(id:id ?? UUID(),name:cleaned,routine:routine,timer:timer)
        if let id{guard let index=customScenarios.firstIndex(where:{$0.id==id}) else{return false};customScenarios[index]=entry}
        else {guard customScenarios.count<CustomPetScenario.maxCount else{return false};customScenarios.append(entry)}
        persistCustom();return true
    }
    func moveCustom(_ id:UUID,direction:Int){
        guard let index=customScenarios.firstIndex(where:{$0.id==id}),customScenarios.indices.contains(index+direction),abs(direction)==1 else{return}
        customScenarios.swapAt(index,index+direction);persistCustom()
    }
    func deleteCustom(_ id:UUID){customScenarios.removeAll{$0.id==id};persistCustom()}
    private func persistCustom(){if let data=try? JSONEncoder().encode(customScenarios),data.count<=8192{preferences?.set(data,forKey:"petCustomScenariosV1")}}
    func runCustom(_ entry:CustomPetScenario){beginRoutine(entry.routine,chosenName:entry.name,timer:entry.timer,useDefaultTimer:false)}

    private var routineStart:Date?
    var routineActive:Bool {routinePose(at:now) != nil}
    var canStartRoutine:Bool {desktopMascot && !resting && !lowBattery && !sessionActive && !workingActive && !trainingActive}
    func routinePose(at date:Date)->String? {guard let routine,let start=routineStart else{return nil};return routine.pose(at:date.timeIntervalSince(start))}
    func beginRoutine(_ value:PetRoutine,chosenName:String?=nil,timer:SessionPreset?=nil,useDefaultTimer:Bool=true){
        guard canStartRoutine else{message="Режим недоступен во время сна, работы или низкого заряда.";return}
        if let chosen=useDefaultTimer ? value.timerPreset:timer {selectPreset(chosen)}
        now=Date();routineStart=now;routine=value;routineLabel=chosenName ?? value.rawValue
        message="Питомец: "+routineLabel;ensureTimer()
    }
    func stopRoutine(){routine=nil;routineStart=nil;routineLabel=""}
    func beginPairs(){pairs.begin()}
    func tapPair(_ index:Int){if pairs.tap(index){signal("Все пары найдены",reaction:.playWin)}}
    func resetPairs(){pairs=PairGame()}

    var roamAction:()->Void={}
    var feedAction:()->Void={}
    func beginGame(){gamePattern=PixelGame.sequence(gameLevel);gameEntered=[];gameShowing=true;gameMessage="Запомните рисунок"}
    func beginGuess(){guard gameShowing,!gamePattern.isEmpty else{return};gameShowing=false;gameMessage="Повторите рисунок"}
    func guess(_ value:Int){
        guard !gameShowing,!gamePattern.isEmpty,gameEntered.count<gamePattern.count,PixelGame.glyphs.indices.contains(value) else{return}
        gameEntered.append(value)
        guard PixelGame.matches(gamePattern,gameEntered) else{gamePattern=[];gameLevel=3;gameMessage="Не совпало. Попробуйте снова.";return}
        if gameEntered.count==gamePattern.count{gamePattern=[];gameLevel=min(5,gameLevel+1);gameMessage="Отлично! Следующий раунд.";signal("Игра завершена",reaction:.playWin)}
    }
    func resetGame(){gamePattern=[];gameEntered=[];gameShowing=false;gameLevel=3;gameMessage="Запомните рисунок"}

    var trainingActive:Bool {trainingUntil.map{$0>now} ?? false}
    var workingActive:Bool {manualWorking || (running && preset != .shortBreak)}
    @Published private(set) var focusEnabled=false
    @Published private(set) var focused:Bool?=nil
    @Published private(set) var focusMessage="Выкл"
    @Published private(set) var trashWatch=false
    @Published private(set) var trashMessage="Выкл"
    private var lastTrashNonempty:Bool?
    private var lastFocusSample=Date.distantPast
    private var lastTrashSample=Date.distantPast
    private var focusToken=0
    var resting:Bool {manualSleep || focused==true}
    var lowBattery:Bool {(battery.percent ?? 100)<=15 && !battery.charging}
    @Published var availability: [ToolTarget:Bool] = [:]
    @Published private(set) var chosenWorkFolder:URL?
    @Published private(set) var chosenProjectLink:String=""
    var projectLinkURL:URL?{ProjectLinkPolicy.validated(chosenProjectLink)}
    @Published var art: NSImage?
    @Published var message = "Готов к работе"
    @Published var eventText = ""
    @Published var eventPulse = false
    @Published private(set) var eventReaction:CompanionReaction?=nil
    @Published var showMusic = false {
        didSet {
            guard !restoringMusicPreference else{return}
            generation += 1; musicDenied=false; lastMedia = .distantPast;mediaBaseline=false;outputBaseline=false
            preferences?.set(showMusic,forKey:"petMusicOptIn")
            requireExistingMusicPermission=false
            if showMusic { music=MusicReading(availability:.waiting); refreshMedia() }
            else { music=MusicReading(availability:.off) }
        }
    }
    private var restoringMusicPreference=false
    private var requireExistingMusicPermission=false
    private static func musicPermissionWithoutPrompt()->Bool {
        guard !NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.Music").isEmpty else{return false}
        let address=NSAppleEventDescriptor(bundleIdentifier:"com.apple.Music")
        guard let desc=address.aeDesc else{return false}
        return AEDeterminePermissionToAutomateTarget(desc,AEEventClass(typeWildCard),AEEventID(typeWildCard),false)==noErr
    }
    @Published var music=MusicReading(availability:.off)
    @Published var output=OutputAudio(device:nil,name:"Звуковой выход",volume:nil,adjustable:false)
    @Published var volumeDraft:Double=0.5
    @Published var battery = PowerStatus(percent:nil,charging:false)
    @Published var network:NetworkState = .unknown
    private var pathMonitor:NWPathMonitor?
    private var eventToken=0
    private var lastMedia=Date.distantPast
    private var lastPower=Date()
    private var generation=0
    private var musicDenied=false
    private var mediaBusy=false
    private var mediaBaseline=false
    private var outputBaseline=false
    private let mediaQueue=DispatchQueue(label:"local.happymac.companion.media",qos:.utility)
    @Published private(set) var hasLocalArt = false
    private var locator: AppLocator
    private let preferences:UserDefaults?
    private var timer:Timer?
    private let realtimeEnabled:Bool
    private var presentationVisible=true
    private var lastKnownNetwork:NetworkState?=nil
    var hide:()->Void = {}
    var quit:()->Void = {}
    init(startClock:Bool=true, preferences:UserDefaults? = .standard, testWorkspace:URL? = nil, loadArt:Bool = true) {
        self.preferences = preferences
        self.seasonal=SeasonalController(preferences:preferences)
        self.realtimeEnabled=startClock
        if startClock {self.battery=PowerStatus.sample()}
        let storedWorkspace = preferences?.string(forKey:"workspacePath").map { URL(fileURLWithPath:$0,isDirectory:true) }
        locator = AppLocator(workspace:testWorkspace ?? storedWorkspace ?? AppLocator.defaultWorkspace,documents:testWorkspace ?? AppLocator.defaultDocuments)
        // The existing application/art lookup root is not the Work project.
        // No project or external link is selected unless the user chose one.
        chosenWorkFolder=ProjectLinkPolicy.folderPath(preferences?.string(forKey:"petWorkProjectFolderV1"))
        if let stored=preferences?.string(forKey:"petWorkProjectLinkV1"),ProjectLinkPolicy.validated(stored) != nil{chosenProjectLink=stored}
        floating = preferences?.object(forKey:"floatingCompanion") as? Bool ?? false
        desktopMascot=preferences?.object(forKey:"desktopMascot") as? Bool ?? true
        preset=SessionPreset(rawValue:preferences?.integer(forKey:"petSessionPreset") ?? 0) ?? .shortBreak
        customScenarios=CustomPetScenario.decoded(preferences?.data(forKey:"petCustomScenariosV1"))
        manualSleep=preferences?.object(forKey:"petManualSleep") as? Bool ?? false
        if preferences?.bool(forKey:"petMusicOptIn")==true {
            self.restoringMusicPreference=true
            self.requireExistingMusicPermission=true;self.showMusic=true
            self.music=MusicReading(availability:.waiting)
            self.restoringMusicPreference=false
        }
        // No public silent TCC preflight exists for this directory metadata.
        if preferences?.bool(forKey:"petTrashOptIn")==true {self.trashMessage="Выбор сохранён; включите снова для проверки доступа"}
        // Restore only the user's prior explicit Focus opt-in; never prompt on launch.
        if preferences?.bool(forKey:"petFocusOptIn")==true {
            let center=INFocusStatusCenter.default
            if center.authorizationStatus == .authorized {
                focusEnabled=true;focused=center.focusStatus.isFocused
                focusMessage=focused.map{$0 ? "Фокус активен":"Фокус не активен"} ?? "Статус не предоставлен"
            } else {
                focusMessage="Требуется разрешение Focus"
                if center.authorizationStatus == .denied || center.authorizationStatus == .restricted {
                    preferences?.set(false,forKey:"petFocusOptIn")
                }
            }
        }
        refresh(loadArt:loadArt)
        if startClock {
            ensureTimer()
            let monitor=NWPathMonitor()
            monitor.pathUpdateHandler={ [weak self] path in
                let next=NetworkState.from(path.status)
                DispatchQueue.main.async {
                    guard let self else{return}
                    if next != .unknown {
                        if self.presentationVisible,let old=self.lastKnownNetwork,old != next {self.signal(next.label,reaction:.network)}
                        self.lastKnownNetwork=next
                    }
                    if self.network != next {self.network=next}
                }
            }
            monitor.start(queue:DispatchQueue(label:"local.happymac.companion.network"));pathMonitor=monitor
        }
    }
    private func ensureTimer(){
        guard realtimeEnabled,timer==nil,presentationVisible || running else{return}
        let t=Timer(timeInterval:1,repeats:true){[weak self] _ in
            guard let self else{return}
            self.advanceSession(to:Date())
            if let training=self.trainingUntil,training<=self.now {self.trainingUntil=nil}
            if self.routine != nil && (self.routinePose(at:self.now)==nil || !self.canStartRoutine){self.stopRoutine()}
            if self.presentationVisible {
                if self.showMusic && self.now.timeIntervalSince(self.lastMedia)>=4 {self.refreshMedia()}
                if self.focusEnabled && self.now.timeIntervalSince(self.lastFocusSample)>=15 {self.sampleFocus()}
                if self.trashWatch && self.now.timeIntervalSince(self.lastTrashSample)>=30 {self.sampleTrash()}
                if self.now.timeIntervalSince(self.lastPower)>=30 {
                    self.lastPower=self.now
                    let next=PowerStatus.sample()
                    if self.battery.percent != nil && next.percent != nil && self.battery.charging != next.charging {self.signal(next.charging ? "Зарядка началась":"Зарядка приостановлена",reaction:.power)}
                    self.battery=next
                }
            } else if !self.running {self.timer?.invalidate();self.timer=nil}
        }
        t.tolerance=0.1;RunLoop.main.add(t,forMode:.common);timer=t
    }
    func setPresentationVisible(_ visible:Bool){
        guard realtimeEnabled else{return}
        if presentationVisible != visible {
            presentationVisible=visible
            if visible {
                advanceSession(to:Date());if routinePose(at:now)==nil{stopRoutine()}
                // New baseline after hiding; not an invented charge event.
                battery=PowerStatus.sample();lastPower=now;lastMedia = .distantPast
                mediaBaseline=false;outputBaseline=false;lastTrashNonempty=nil
                lastFocusSample = .distantPast;lastTrashSample = .distantPast
                ensureTimer()
            } else {
                generation+=1
                if !running {timer?.invalidate();timer=nil}
            }
        }
    }
    deinit { timer?.invalidate();pathMonitor?.cancel() }
    func setFocusSharing(_ on:Bool){
        focusToken+=1;let token=focusToken
        if !on {focusEnabled=false;focused=nil;focusMessage="Выкл";preferences?.set(false,forKey:"petFocusOptIn");return}
        let center=INFocusStatusCenter.default
        switch center.authorizationStatus {
        case .authorized:focusEnabled=true;preferences?.set(true,forKey:"petFocusOptIn");sampleFocus()
        case .notDetermined:
            focusMessage="Требуется разрешение macOS"
            // This method is only called by a deliberate UI toggle/button.
            center.requestAuthorization{[weak self] status in
                DispatchQueue.main.async {
                    guard let self,self.focusToken==token else{return}
                    self.focusEnabled=status == .authorized
                    self.preferences?.set(self.focusEnabled,forKey:"petFocusOptIn")
                    if self.focusEnabled {self.sampleFocus()}
                    else {self.focused=nil;self.focusMessage="Доступ не предоставлен"}
                }
            }
        default:focusEnabled=false;focused=nil;focusMessage="Доступ недоступен";preferences?.set(false,forKey:"petFocusOptIn")
        }
    }
    private func sampleFocus(){
        guard focusEnabled else{return}
        lastFocusSample=Date()
        let center=INFocusStatusCenter.default
        guard center.authorizationStatus == .authorized else{focusEnabled=false;focused=nil;focusMessage="Доступ недоступен";preferences?.set(false,forKey:"petFocusOptIn");return}
        let value=center.focusStatus.isFocused
        if focused != value {focused=value}
        let message=value.map{$0 ? "Фокус активен":"Фокус не активен"} ?? "Статус не предоставлен"
        if focusMessage != message {focusMessage=message}
    }
    func setTrashWatch(_ on:Bool){
        trashWatch=on;lastTrashNonempty=nil
        preferences?.set(on,forKey:"petTrashOptIn")
        if on {sampleTrash()} else {trashMessage="Выкл"}
    }
    private func sampleTrash(){
        guard trashWatch else{return}
        lastTrashSample=Date()
        guard #available(macOS 14.0,*) else{trashWatch=false;lastTrashNonempty=nil;preferences?.set(false,forKey:"petTrashOptIn");trashMessage="Требуется macOS 14+";return}
        // Public directory aggregate metadata only; never enumerate filenames or
        // access the contents. If unavailable, disable rather than retry/ask.
        guard let trash=FileManager.default.urls(for:.trashDirectory,in:.userDomainMask).first,
              let count=(try? trash.resourceValues(forKeys:[.directoryEntryCountKey]))?.directoryEntryCount,count>=0 else {
            trashWatch=false;lastTrashNonempty=nil;preferences?.set(false,forKey:"petTrashOptIn");trashMessage="Недоступно";return
        }
        let nonempty=count>0
        if TrashTransition.emptied(previous:lastTrashNonempty,current:nonempty){signal("Локальная корзина пуста",reaction:.trash)}
        lastTrashNonempty=nonempty
        let label=nonempty ? "Не пуста":"Пуста"
        if trashMessage != label {trashMessage=label}
    }
    func localBrightnessChanged(_ previous:PetLocalBrightness,_ value:PetLocalBrightness){
        guard previous != value,presentationVisible else{return}
        signal(value.value>previous.value ? "Образ питомца ярче":"Образ питомца тусклее",
               reaction:value.value>previous.value ? .brightnessUp:.brightnessDown)
    }
    func dashboardPulsePermitted(_ reaction:CompanionReaction?)->Bool{
        SeasonalReactionVisibility.dashboardPulse(reaction,settings:seasonal.settings,visible:presentationVisible,
            resting:resting,lowBattery:lowBattery,working:workingActive,training:trainingActive,
            reduceMotion:realtimeEnabled ? NSWorkspace.shared.accessibilityDisplayShouldReduceMotion:false)
    }
    func dismissEvent(){
        eventToken+=1;eventText="";eventPulse=false;eventReaction=nil
    }
    func signal(_ text:String,reaction:CompanionReaction = .other) {
        if eventText==text && eventReaction==reaction{return}
        // An explicit new own action remains visible; unrelated ambient
        // changes cannot replace a higher-priority own notice.
        if !eventText.isEmpty,let current=eventReaction,
           ![.timer,.timerDone,.ownReminder,.playWin,.treat].contains(reaction),
           CompanionEventPriority.value(current)>CompanionEventPriority.value(reaction){return}
        eventReaction=reaction
        eventToken += 1;let token=eventToken
        eventText=text
        eventPulse = dashboardPulsePermitted(reaction)
        DispatchQueue.main.asyncAfter(deadline:.now()+0.55) { [weak self] in if self?.eventToken==token {self?.eventPulse=false} }
        DispatchQueue.main.asyncAfter(deadline:.now()+4) { [weak self] in if self?.eventToken==token {self?.dismissEvent()} }
    }
    func refreshMedia() {
        guard showMusic,presentationVisible else{return}
        lastMedia=Date()
        let current=OutputAudio.sample()
        if output.device != current.device {volumeDraft=Double(current.volume ?? 0.5);if outputBaseline,output.device != nil {signal("Звуковой выход изменился",reaction:.output)}}
        output=current;outputBaseline=true
        guard !mediaBusy && !musicDenied else{return}
        guard !NSRunningApplication.runningApplications(withBundleIdentifier:"com.apple.Music").isEmpty else {
            if mediaBaseline && music.playing && seasonal.settings.musicReactions {signal("Музыка остановилась",reaction:.musicPause)}
            music=MusicReading(availability:.notRunning);mediaBaseline=true;return
        }
        if requireExistingMusicPermission && !Self.musicPermissionWithoutPrompt() {
            musicDenied=true;music=MusicReading(availability:.denied)
            return
        }
        mediaBusy=true;let token=generation
        mediaQueue.async { [weak self] in
            let result=MusicReading.sample()
            DispatchQueue.main.async {
                guard let self else{return};self.mediaBusy=false
                guard self.showMusic && self.presentationVisible && self.generation==token else{return}
                self.musicDenied=result.availability == .denied
                if !self.musicDenied && result.availability != .unavailable {self.requireExistingMusicPermission=true}
                if self.mediaBaseline,self.seasonal.settings.musicReactions,let event=CompanionMusicTransition.event(before:self.music,after:result){
                    let label:String
                    switch event{case .musicTrack:label="Трек изменился";case .musicPlay:label="Музыка воспроизводится";default:label="Музыка на паузе или остановлена"}
                    self.signal(label,reaction:event)
                }
                self.music=result;self.mediaBaseline=true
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
        if !realtimeEnabled {
            availability=Dictionary(uniqueKeysWithValues:ToolTarget.allCases.map{($0,$0 == .workspace || ($0 == .projectLink && projectLinkURL != nil))})
            return
        }
        availability=Dictionary(uniqueKeysWithValues:ToolTarget.allCases.map {($0,locator.available($0))})
        availability[.workspace]=true // choose a folder if none selected
        availability[.projectLink]=projectLinkURL != nil
        if loadArt {
            art=locator.art(); hasLocalArt = art != nil
        }
    }
    func time()->String {
        let f=DateFormatter(); f.locale=Locale(identifier:"ru_RU");f.dateFormat="HH:mm"
        return f.string(from:now)
    }
    var remaining:Int {if let pausedSeconds{return pausedSeconds};if sessionFinished{return 0};guard let deadline else{return preset.rawValue};return max(0,Int(ceil(deadline.timeIntervalSince(now))))}
    var running:Bool { deadline != nil && remaining > 0 }
    var elapsed:Double {min(1,max(0,Double(preset.rawValue-remaining)/Double(preset.rawValue)))}
    var countdown:String { String(format:"%02d:%02d",remaining/60,remaining%60) }
    func toggleTraining(){
        now=Date()
        if trainingActive {trainingUntil=nil}
        else {trainingUntil=now.addingTimeInterval(15);ensureTimer()}
    }
    func toggleWorking(){manualWorking.toggle()}
    func advanceSession(to date:Date) {
        now=date
        guard let deadline,deadline<=date else{return}
        self.deadline=nil;pausedSeconds=nil;sessionFinished=true
        signal(preset.title+" · завершено",reaction:.timerDone)
    }
    func selectPreset(_ value:SessionPreset) {
        guard !sessionActive else{return}
        preset=value;sessionFinished=false
    }
    func toggleTimer() {
        advanceSession(to:Date())
        if running {
            pausedSeconds=remaining;deadline=nil;message="Таймер на паузе"
            signal(message,reaction:.timer)
        } else {
            let duration=pausedSeconds ?? preset.rawValue
            pausedSeconds=nil;sessionFinished=false
            deadline=now.addingTimeInterval(Double(duration));message=preset.title
            signal(message,reaction:.timer);ensureTimer()
        }
    }
    func resetTimer() {deadline=nil;pausedSeconds=nil;sessionFinished=false;message="Таймер сброшен"}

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
    func chooseWorkProject(){
        guard realtimeEnabled else{return}
        let panel=NSOpenPanel();panel.canChooseDirectories=true;panel.canChooseFiles=false
        panel.allowsMultipleSelection=false;panel.prompt="Выбрать";panel.message="Выберите папку рабочего проекта. Ничего не открывается автоматически."
        if let chosenWorkFolder{panel.directoryURL=chosenWorkFolder}
        panel.begin{[weak self] answer in
            guard let self,answer == .OK,let url=panel.url,url.isFileURL else{return}
            self.chosenWorkFolder=url;self.preferences?.set(url.path,forKey:"petWorkProjectFolderV1")
            self.message="Папка работы выбрана"
        }
    }
    func clearWorkProject(){
        chosenWorkFolder=nil;preferences?.removeObject(forKey:"petWorkProjectFolderV1")
        message="Выбор рабочей папки очищен"
    }
    @discardableResult func saveProjectLink(_ raw:String)->Bool{
        let text=raw.trimmingCharacters(in:.whitespacesAndNewlines)
        guard let url=ProjectLinkPolicy.validated(text) else{message="Нужна HTTPS-ссылка без логина, параметров и фрагмента";return false}
        chosenProjectLink=url.absoluteString;preferences?.set(chosenProjectLink,forKey:"petWorkProjectLinkV1")
        availability[.projectLink]=true;message="Ссылка сохранена, не открыта";return true
    }
    func clearProjectLink(){
        chosenProjectLink="";preferences?.removeObject(forKey:"petWorkProjectLinkV1")
        availability[.projectLink]=false;message="Ссылка проекта очищена"
    }
    func open(_ target:ToolTarget) {
        // Only explicit buttons/menu actions; synthetic fixtures cannot open anything.
        guard realtimeEnabled else{return}
        if target == .workspace {
            guard let folder=chosenWorkFolder else{chooseWorkProject();return}
            var directory:ObjCBool=false
            guard FileManager.default.fileExists(atPath:folder.path,isDirectory:&directory),directory.boolValue else{message="Папка работы недоступна. Выберите другую.";return}
            message=NSWorkspace.shared.open(folder) ? "Открываю рабочий проект":"Папка не открылась"
            return
        }
        if target == .projectLink {
            guard let url=projectLinkURL else{message="Ссылка проекта не настроена";return}
            message=NSWorkspace.shared.open(url) ? "Открываю выбранную ссылку проекта":"Браузер не открылся"
            return
        }
        if target == .launchers {
            if let folder=locator.folder(target) {message=NSWorkspace.shared.open(folder) ? "Открываю папку":"Папка не открылась"}
            else{message="Папка не найдена"}
            return
        }
        if let id=target.expectedID,let running=NSRunningApplication.runningApplications(withBundleIdentifier:id).first(where:{!$0.isTerminated}) {
            _=running.activate(options:[])
            message=target.title+" уже открыт"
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
struct CompanionNoticeCard:View {
    let title:String,icon:String
    let dismiss:()->Void
    var compact=false
    var body:some View {
        HStack(spacing:4){
            Image(systemName:icon).font(.system(size:compact ? 8:13,weight:.semibold)).accessibilityHidden(true)
            Text(title).font(.system(size:compact ? 8:13,weight:.semibold,design:.monospaced)).lineLimit(compact ? 1:2).minimumScaleFactor(compact ? 0.7:1)
                .frame(maxWidth:.infinity,alignment:.leading)
            Button(action:dismiss){Image(systemName:"xmark").font(.system(size:compact ? 8:13,weight:.bold)).frame(width:compact ? 16:28,height:compact ? 16:28)}
                .buttonStyle(.plain).help("Скрыть событие").accessibilityLabel("Скрыть уведомление")
        }.padding(compact ? 3:6).foregroundStyle(chalk).background(Color(white:0.13))
         .overlay(Rectangle().stroke(Color(white:0.55),lineWidth:1))
         .accessibilityElement(children:.contain).accessibilityLabel("Локальное уведомление питомца")
    }
}
struct DashboardPetArt:View {
    let art:NSImage?
    @ObservedObject var motion:MascotMotion
    @ObservedObject var seasonal:SeasonalController
    var body:some View {
        Group {
            if let image=motion.frame ?? art{
                Image(nsImage:image).resizable().interpolation(.none).scaledToFit().padding(9).accessibilityLabel("Ваш рисунок Happy Mac")
            }else{BasicPixelMark().frame(width:90,height:86)}
        }.brightness(seasonal.visual.brightness.value)
         .frame(maxWidth:.infinity,maxHeight:.infinity)
         .overlay{SeasonalOverlay(controller:seasonal,surface:.dashboard)}
    }
}
struct CompanionView:View {
    @ObservedObject var state:CompanionState
    let motion:MascotMotion
    @State private var hovered=false
    @State private var chargingClock=false
    @State private var appsExpanded=false
    @State private var projectExpanded=false
    @State private var enteredProjectLink=""
    @State private var customExpanded=false
    @State private var customName=""
    @State private var customRoutine=PetRoutine.greeting
    @State private var customTimer=0
    @State private var editing:UUID?
    @State private var deleting:UUID?
    @State private var confirmDelete=false
    init(state:CompanionState,motion:MascotMotion=MascotMotion(),settingsInitiallyExpanded:Bool=false,gamesInitiallyExpanded:Bool=false,customInitiallyExpanded:Bool=false){
        self.state=state;self.motion=motion
        _settingsExpanded=State(initialValue:settingsInitiallyExpanded);_gamesExpanded=State(initialValue:gamesInitiallyExpanded);_customExpanded=State(initialValue:customInitiallyExpanded)
    }
    @State private var settingsExpanded=false
    @State private var gamesExpanded=false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var allowedPulse:Bool{state.eventPulse && state.dashboardPulsePermitted(state.eventReaction)}
    var body:some View {
        Group {
        if chargingClock {
            ChargingClockView(date:state.now,power:state.battery,art:state.art,exit:{chargingClock=false})
        } else {
        ScrollView {
        VStack(spacing:12) {
            HStack {
                Text("HAPPY MAC").font(.system(size:15,weight:.heavy,design:.monospaced))
                Spacer()
                Text(state.time()).font(.system(size:16,weight:.semibold,design:.monospaced)).monospacedDigit()
            }
            .foregroundStyle(chalk)
            ZStack {
                RoundedRectangle(cornerRadius:12).fill(panel)
                RoundedRectangle(cornerRadius:12).stroke(ash.opacity(0.35),lineWidth:1)
                DashboardPetArt(art:state.art,motion:motion,seasonal:state.seasonal)
            }.frame(width:136,height:130)
             .scaleEffect(reduceMotion ? 1 : (allowedPulse ? 1.045 : (hovered ? 1.035 : 1)))
             .offset(y:reduceMotion ? 0 : (allowedPulse || hovered ? -2:0))
             .animation(reduceMotion ? nil : .spring(response:0.35,dampingFraction:0.72),value:hovered)
             .animation(reduceMotion ? nil : .easeInOut(duration:0.38),value:allowedPulse)
             .onHover { hovered=$0 }
            if state.eventText.isEmpty {
                Text("Ваш локальный компаньон").font(.system(size:12,design:.monospaced)).foregroundStyle(ash)
            } else {
                CompanionNoticeCard(title:state.eventText,icon:CompanionToastPolicy.icon(state.eventReaction),dismiss:state.dismissEvent)
                    .transition(.opacity)
                    .animation(reduceMotion || !state.dashboardPulsePermitted(state.eventReaction) ? nil:.easeInOut(duration:0.24),value:state.eventText)
            }
            Text("\(state.battery.explanation) · \(state.network.label)").font(.system(size:12,design:.monospaced)).foregroundStyle(ash).fixedSize(horizontal:false,vertical:true)
            Button { chargingClock=true } label: {
                Label("Часы на зарядке",systemImage:"clock").font(.system(size:12,weight:.semibold,design:.monospaced)).frame(maxWidth:.infinity,minHeight:44)
            }.buttonStyle(.bordered).help("Часы в этом окне, без запрета сна")
            DisclosureGroup("Приложения",isExpanded:$appsExpanded){
            LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:7) {
                ForEach(ToolTarget.allCases.filter{$0 != .projectLink || state.availability[$0] == true}) { target in
                    Button { state.open(target) } label: {
                        VStack(alignment:.leading,spacing:4) {
                            HStack(spacing:5) {
                                Image(systemName:target.symbol).font(.system(size:12,weight:.semibold))
                                Text(target.title).font(.system(size:13,weight:.semibold,design:.monospaced))
                            }
                            Text(state.availability[target] == true ? target.subtitle : "Не найдено")
                                .font(.system(size:12,design:.monospaced)).foregroundStyle(ash)
                        }.frame(maxWidth:.infinity,alignment:.leading).padding(10)
                         .background(panel,in:RoundedRectangle(cornerRadius:8))
                         .overlay(RoundedRectangle(cornerRadius:8).stroke(ash.opacity(0.18),lineWidth:1))
                    }.buttonStyle(.plain)
                     .disabled(state.availability[target] != true)
                     .help(target.subtitle)
                }
            }
            }.padding(9).background(panel,in:RoundedRectangle(cornerRadius:8))
            VStack(spacing:5) {
                HStack {
                    Text("ТАЙМЕР").font(.system(size:12,weight:.semibold,design:.monospaced)).foregroundStyle(ash)
                    Text(state.countdown).font(.system(size:20,weight:.bold,design:.monospaced)).monospacedDigit()
                    Spacer()
                    Button(state.running ? "Пауза":(state.pausedSeconds != nil ? "Продолжить":"Старт")) {state.toggleTimer()}.buttonStyle(.bordered).controlSize(.regular)
                    Button {state.resetTimer()} label:{Image(systemName:"arrow.counterclockwise")}.buttonStyle(.bordered).controlSize(.regular).help("Сбросить таймер").accessibilityLabel("Сбросить таймер")
                }
                HStack {
                    Picker("Режим",selection:Binding(get:{state.preset},set:{state.selectPreset($0)})) {
                        ForEach(SessionPreset.allCases){value in Text(value.title).tag(value)}
                    }.labelsHidden().disabled(state.sessionActive).controlSize(.regular)
                    Spacer()
                    Text(state.sessionLabel).font(.system(size:12,design:.monospaced)).foregroundStyle(ash).fixedSize(horizontal:false,vertical:true)
                }
                ProgressView(value:state.elapsed).progressViewStyle(.linear).tint(chalk)
            }.padding(9).background(panel,in:RoundedRectangle(cornerRadius:8))
            if state.showMusic {
                VStack(alignment:.leading,spacing:6) {
                    Text(state.music.name.isEmpty ? state.music.label:state.music.name).font(.system(size:12,weight:.semibold,design:.monospaced)).lineLimit(1)
                    if !state.music.artist.isEmpty {Text(state.music.artist).font(.system(size:12,design:.monospaced)).foregroundStyle(ash).fixedSize(horizontal:false,vertical:true)}
                    if let progress=state.music.progress {ProgressView(value:progress).tint(chalk)}
                    HStack {
                        Button {state.controlMusic(.previous)} label:{Image(systemName:"backward.fill")}.help("Предыдущий трек")
                        Button {state.controlMusic(.playPause)} label:{Image(systemName:state.music.playing ? "pause.fill":"play.fill")}.help("Воспроизвести / пауза")
                        Button {state.controlMusic(.next)} label:{Image(systemName:"forward.fill")}.help("Следующий трек")
                        Spacer()
                    }.disabled(state.music.availability == .off || state.music.availability == .notRunning || state.music.availability == .denied || state.music.availability == .unavailable || state.music.availability == .waiting)
                }.padding(9).background(panel,in:RoundedRectangle(cornerRadius:8))
            }
            VStack(alignment:.leading,spacing:6){
                Text("СЦЕНАРИИ ПИТОМЦА").font(.system(size:12,weight:.semibold,design:.monospaced)).foregroundStyle(ash)
                LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:6){
                    ForEach(PetRoutine.allCases){routine in
                        Button(routine.rawValue){state.beginRoutine(routine)}.disabled(!state.canStartRoutine).controlSize(.regular)
                    }
                    Button("Прогулка / стоп",action:state.roamAction).controlSize(.regular)
                    Button("Угостить",action:state.feedAction).controlSize(.regular)
                    Button(state.manualSleep ? "Разбудить":"Сон"){state.manualSleep.toggle()}.controlSize(.regular)
                    Button(state.manualWorking ? "Поза · стоп":"Рабочая поза"){state.toggleWorking()}.controlSize(.regular)
                }
                if let routine=state.routine,state.routineActive{
                    HStack{Text(state.routineLabel.isEmpty ? routine.rawValue:state.routineLabel).font(.system(size:12,design:.monospaced));Spacer();Button("Стоп"){state.stopRoutine()}.controlSize(.regular)}
                }
            }.padding(9).background(panel,in:RoundedRectangle(cornerRadius:8))
            DisclosureGroup("Свои сценарии",isExpanded:$customExpanded){
                VStack(alignment:.leading,spacing:7){
                    ForEach(Array(state.customScenarios.enumerated()),id:\.element.id){entry in
                        HStack{
                            Button(entry.element.name){state.runCustom(entry.element)}.disabled(!state.canStartRoutine)
                            Spacer()
                            Button{state.moveCustom(entry.element.id,direction:-1)}label:{Image(systemName:"arrow.up")}.disabled(entry.offset==0).help("Выше")
                            Button{state.moveCustom(entry.element.id,direction:1)}label:{Image(systemName:"arrow.down")}.disabled(entry.offset+1>=state.customScenarios.count).help("Ниже")
                            Button{editing=entry.element.id;customName=entry.element.name;customRoutine=entry.element.routine;customTimer=entry.element.timer?.rawValue ?? 0}label:{Image(systemName:"pencil")}.help("Изменить")
                            Button{deleting=entry.element.id;confirmDelete=true}label:{Image(systemName:"trash")}.help("Удалить сценарий")
                        }.controlSize(.regular)
                    }
                    TextField("Название (до 32 символов)",text:$customName)
                    Picker("Действие",selection:$customRoutine){ForEach(PetRoutine.allCases){Text($0.rawValue).tag($0)}}
                    Picker("Режим таймера",selection:$customTimer){
                        Text("Не менять").tag(0)
                        ForEach(SessionPreset.allCases){Text($0.title).tag($0.rawValue)}
                    }
                    Text("Таймер только выбирается, старт отдельно. Продолжительность анимации: \(Int(customRoutine.duration)) с.").font(.system(size:12)).foregroundStyle(ash)
                    HStack{
                        Button(editing==nil ? "Добавить":"Сохранить"){
                            if state.saveCustom(editing:editing,name:customName,routine:customRoutine,timer:SessionPreset(rawValue:customTimer)){
                                customName="";editing=nil;customTimer=0
                            }
                        }.disabled(CustomPetScenario.cleanName(customName)==nil || (editing==nil && state.customScenarios.count>=CustomPetScenario.maxCount))
                        if editing != nil{Button("Отмена"){editing=nil;customName="";customTimer=0}}
                    }.controlSize(.regular)
                    Text("Только локальные сценарии питомца, без команд системе, скриптов и сети.").font(.system(size:12)).foregroundStyle(ash)
                }.padding(.top,6)
            }.padding(9).background(panel,in:RoundedRectangle(cornerRadius:8))
            .confirmationDialog("Удалить свой сценарий?",isPresented:$confirmDelete){
                Button("Удалить",role:.destructive){if let deleting{state.deleteCustom(deleting)};deleting=nil}
                Button("Отмена",role:.cancel){deleting=nil}
            }
            DisclosureGroup("Игры",isExpanded:$gamesExpanded){
                VStack(alignment:.leading,spacing:8){
                Text(state.gameMessage).font(.system(size:12,design:.monospaced))
                if state.gameShowing{
                    Text(state.gamePattern.map{PixelGame.glyphs[$0]}.joined(separator:"  ")).font(.system(size:19,weight:.bold,design:.monospaced))
                    Button("Готов повторить"){state.beginGuess()}.controlSize(.regular)
                }else if !state.gamePattern.isEmpty{
                    HStack{ForEach(PixelGame.glyphs.indices,id:\.self){i in Button(PixelGame.glyphs[i]){state.guess(i)}.controlSize(.regular)}}
                    Text("Введено: \(state.gameEntered.count)").font(.system(size:12))
                }else{Button("Игра: запомни рисунок"){state.beginGame()}.controlSize(.regular)}
                Button("Сброс игры"){state.resetGame()}.buttonStyle(.plain).font(.system(size:12))

                    Divider()
                    Text("НАЙДИ ПАРЫ").font(.system(size:12,weight:.semibold,design:.monospaced)).foregroundStyle(ash)
                    if state.pairs.deck.isEmpty || state.pairs.completed{
                        Button(state.pairs.completed ? "Новая партия":"Начать пары"){state.beginPairs()}.controlSize(.regular)
                    }
                    if !state.pairs.deck.isEmpty{
                        LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible()),GridItem(.flexible())],spacing:6){
                            ForEach(state.pairs.deck.indices,id:\.self){i in
                                Button(state.pairs.visible(i) ? PixelGame.glyphs[state.pairs.deck[i]]:"?"){state.tapPair(i)}
                                    .font(.system(size:17,weight:.bold,design:.monospaced)).disabled(state.pairs.matched.contains(i))
                                    .accessibilityLabel(state.pairs.visible(i) ? "Фигура "+PixelGame.glyphs[state.pairs.deck[i]]:"Закрытая карточка \(i+1)")
                            }
                        }
                        Text("Ходы: \(state.pairs.turns) · Пары: \(state.pairs.matched.count/2)/3").font(.system(size:12))
                        Button("Сброс пар"){state.resetPairs()}.buttonStyle(.plain).font(.system(size:12))
                    }
                }.padding(.top,6)
            }.padding(9).background(panel,in:RoundedRectangle(cornerRadius:8))
            DisclosureGroup("Настройки и разрешения",isExpanded:$settingsExpanded){
                VStack(alignment:.leading,spacing:8){
                    DisclosureGroup("Рабочий проект (необязательно)",isExpanded:$projectExpanded){
                        VStack(alignment:.leading,spacing:5){
                            Text(state.chosenWorkFolder==nil ? "Рабочая папка не выбрана":"Рабочая папка выбрана").font(.system(size:12))
                            Button("Выбрать папку работы"){state.chooseWorkProject()}.controlSize(.regular)
                            if state.chosenWorkFolder != nil{Button("Очистить выбор папки"){state.clearWorkProject()}.controlSize(.regular)}
                            if let host=state.projectLinkURL?.host{Text("Ссылка проекта: "+host).font(.system(size:12))}
                            TextField("HTTPS-ссылка проекта",text:$enteredProjectLink)
                                .onChange(of:enteredProjectLink){v in if v.count>2000{enteredProjectLink=String(v.prefix(2000))}}
                            Button("Сохранить ссылку"){if state.saveProjectLink(enteredProjectLink){enteredProjectLink=""}}
                                .disabled(ProjectLinkPolicy.validated(enteredProjectLink.trimmingCharacters(in:.whitespacesAndNewlines))==nil).controlSize(.regular)
                            if state.projectLinkURL != nil{Button("Удалить ссылку проекта"){state.clearProjectLink()}.controlSize(.regular)}
                            Text("Работа — общий сценарий. Папка и ссылка выбираются отдельно и открываются только по вашему нажатию.").font(.system(size:12)).foregroundStyle(ash)
                        }.padding(.top,5)
                    }
                    SeasonalSettingsView(controller:state.seasonal,brightnessChanged:state.localBrightnessChanged)
                    Toggle("Музыка и звук",isOn:$state.showMusic).font(.system(size:12,design:.monospaced)).toggleStyle(.switch).controlSize(.regular)
                    Text(state.showMusic ? "Музыка: "+state.music.label:"Музыка: выключено").font(.system(size:12)).foregroundStyle(ash)
                    if state.showMusic {
                    Text(state.output.name).font(.system(size:12,design:.monospaced)).foregroundStyle(ash).fixedSize(horizontal:false,vertical:true)
                    if state.output.adjustable {
                        HStack {
                            Slider(value:$state.volumeDraft,in:0...1).tint(chalk).accessibilityLabel("Предлагаемая громкость")
                            Button("Применить") {state.applyVolume()}.controlSize(.regular)
                        }
                    }
                    Button("Настройки звука") {OutputAudio.openSoundSettings()}.buttonStyle(.plain)
                        .font(.system(size:12,design:.monospaced)).help("Открыть Системные настройки; выберите Звук")
                    Text("Пульсация статуса, не анализ ритма").font(.system(size:12,design:.monospaced)).foregroundStyle(ash)

                    }
            Toggle("Связать сон с Фокусом",isOn:Binding(get:{state.focusEnabled},set:{state.setFocusSharing($0)})).font(.system(size:12,design:.monospaced)).toggleStyle(.switch).controlSize(.regular)
                .help("Только разрешённый общий статус Фокуса, не конкретный режим и не уведомления. "+state.focusMessage)
            Toggle("Реакция на пустую корзину",isOn:Binding(get:{state.trashWatch},set:{state.setTrashWatch($0)})).font(.system(size:12,design:.monospaced)).toggleStyle(.switch).controlSize(.regular)
                .help("Только доступный суммарный признак локальной корзины, без имён файлов. "+state.trashMessage)
            Toggle("Питомец на рабочем столе",isOn:$state.desktopMascot).font(.system(size:12,design:.monospaced)).toggleStyle(.switch).controlSize(.regular)
            Toggle("Плавающее окно управления",isOn:$state.floating).font(.system(size:12,design:.monospaced)).toggleStyle(.switch).controlSize(.regular)

                    Text("Focus: "+state.focusMessage+" · Корзина: "+state.trashMessage).font(.system(size:12)).foregroundStyle(ash)
                    Text("Разрешения и музыка изменяются только здесь по вашему выбору.").font(.system(size:12)).foregroundStyle(ash)
                }.padding(.top,6)
            }.padding(9).background(panel,in:RoundedRectangle(cornerRadius:8))
            VStack(spacing:8) {
                HStack(spacing:8) {
                Button("Папка приложений") { state.chooseWorkspace() }.buttonStyle(.plain).help("Выбрать папку с приложениями и локальным артом; не рабочий проект")
                Button("Обновить") { state.refresh();state.message="Список обновлён" }.buttonStyle(.plain)
                }
                HStack(spacing:8) {
                Spacer()
                Button("Скрыть",action:state.hide).buttonStyle(.plain)
                Button("Закрыть",action:state.quit).buttonStyle(.plain).foregroundStyle(chalk)
                }
            }.font(.system(size:12,weight:.medium,design:.monospaced))
            Text(state.message).font(.system(size:12,design:.monospaced)).foregroundStyle(ash).fixedSize(horizontal:false,vertical:true)
        }.padding(15)
         .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.top)
         .foregroundStyle(chalk)
        }.background(graphite)
        }
        }.onExitCommand { chargingClock=false }
    }
}
struct MascotPosition:Equatable {
    let x:Double
    let y:Double
    static let initial=MascotPosition(x:0,y:0)
    static func clamp(_ value:Double)->Double {value.isFinite ? max(0,min(1,value)):0}
    init(x:Double,y:Double){self.x=Self.clamp(x);self.y=Self.clamp(y)}
}
enum MascotPlacement {
    static func frame(visible:CGRect,position:MascotPosition = .initial)->CGRect {
        let w=min(112,max(40,visible.width-24)),h=min(122,max(40,visible.height-24))
        let dx=max(0,visible.width-w-24),dy=max(0,visible.height-h-24)
        return CGRect(x:visible.minX+12+dx*CGFloat(position.x),y:visible.minY+12+dy*CGFloat(position.y),width:w,height:h)
    }
    static func clamp(origin:CGPoint,visible:CGRect,size:CGSize)->CGRect {
        let x=max(visible.minX+12,min(origin.x,visible.maxX-size.width-12))
        let y=max(visible.minY+12,min(origin.y,visible.maxY-size.height-12))
        return CGRect(origin:CGPoint(x:x,y:y),size:size)
    }
    static func position(frame:CGRect,visible:CGRect)->MascotPosition {
        let dx=max(0,visible.width-frame.width-24),dy=max(0,visible.height-frame.height-24)
        return MascotPosition(x:dx>0 ? Double((frame.minX-visible.minX-12)/dx):0,
                              y:dy>0 ? Double((frame.minY-visible.minY-12)/dy):0)
    }
    static func isDrag(_ distance:CGFloat)->Bool {distance>=5}
}
enum MascotMotionPolicy {
    static func shouldAnimate(enabled:Bool,visible:Bool,unoccluded:Bool,reduceMotion:Bool,dragging:Bool)->Bool {
        enabled && visible && unoccluded && !reduceMotion
    }
}
final class MascotMotion:ObservableObject {
    @Published var bob=false
    @Published var reaction:CompanionReaction?=nil
    @Published var frame:NSImage?=nil
    @Published var pose="idle"
    @Published var swayAngle:Double=0
    @Published var noticeText=""
    @Published var noticeIcon="sparkle"
}
struct DesktopMascotView:View {
    let art:NSImage?
    @ObservedObject var motion:MascotMotion
    @ObservedObject var seasonal:SeasonalController
    let openControls:()->Void
    let hideMascot:()->Void
    let quit:()->Void
    let lookChanged:(Bool)->Void
    let dragChanged:()->Void
    let dragEnded:()->Void
    let resetPosition:()->Void
    let toggleTimer:()->Void
    let toggleSleep:()->Void
    let toggleTraining:()->Void
    let toggleWorking:()->Void
    let roam:()->Void
    let feed:()->Void
    let dismissNotice:()->Void
    let openTool:(ToolTarget)->Void
    let availability:[ToolTarget:Bool]
    @State private var hovered=false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body:some View {
        Group {
            if let image=motion.frame ?? art {
                Image(nsImage:image).resizable().interpolation(.none).scaledToFit()
            } else {
                BasicPixelMark().frame(width:64,height:64)
            }
        }.brightness(seasonal.visual.brightness.value)
         .padding(3).frame(maxWidth:.infinity,maxHeight:.infinity)
         .overlay{SeasonalOverlay(controller:seasonal,surface:.desktop)}
         .offset(y:reduceMotion || motion.frame != nil ? 0:(motion.reaction == .timerDone ? -6 : (motion.reaction != nil ? -3 : (motion.bob ? -3:(hovered ? -2:0)))))
         .rotationEffect(.degrees(reduceMotion ? 0:(motion.frame != nil ? motion.swayAngle:(motion.reaction == .network ? 2:(motion.reaction == .music || motion.bob ? -1.5:0)))))
         .scaleEffect(reduceMotion ? 1:(motion.frame==nil && motion.reaction == .power ? 1.04:(hovered ? 1.025:1)))
         .overlay(alignment:.topTrailing) {
             if motion.pose=="sleep" {Text("z").font(.system(size:12,weight:.bold,design:.monospaced)).foregroundStyle(chalk).padding(5).accessibilityHidden(true)}
         }
         .contentShape(Rectangle()).background(Color.clear)
         .help("Happy Mac · нажмите для управления, перетащите для перемещения")
         .accessibilityLabel("Питомец Happy Mac, открыть управление"+(motion.pose=="sleep" ? ", сон":(motion.pose=="lowBattery" ? ", низкий заряд":"")))
         .accessibilityAddTraits(.isButton).accessibilityAction(named:Text("Открыть управление"),openControls)
         .onContinuousHover {phase in
             switch phase {
             case .active:hovered=true;lookChanged(true)
             case .ended:hovered=false;lookChanged(false)
             }
         }
         .animation(reduceMotion ? nil : .spring(response:0.35,dampingFraction:0.80),value:hovered)
         .animation(reduceMotion ? nil : .easeInOut(duration:0.42),value:motion.bob)
         .animation(reduceMotion ? nil : .spring(response:0.38,dampingFraction:0.78),value:motion.reaction)
         .animation(reduceMotion ? nil : .easeInOut(duration:0.22),value:motion.swayAngle)
         .gesture(
            DragGesture(minimumDistance:5,coordinateSpace:.local)
                .onChanged{_ in dragChanged()}.onEnded{_ in dragEnded()}
                .exclusively(before:TapGesture().onEnded{openControls()})
         )
         .overlay(alignment:.bottom){
             if !motion.noticeText.isEmpty {
                 CompanionNoticeCard(title:motion.noticeText,icon:motion.noticeIcon,dismiss:dismissNotice,compact:true)
                     .padding(.horizontal,2).transition(.opacity)
                     .animation(reduceMotion ? nil:.easeInOut(duration:0.22),value:motion.noticeText)
             }
         }
         .contextMenu {
             Button("Открыть управление",action:openControls)
             Button("Таймер старт / пауза",action:toggleTimer)
             Button("Сон / пробуждение",action:toggleSleep)
             Button("Разминка 15 с / стоп",action:toggleTraining)
             Button("Рабочий режим / стоп",action:toggleWorking)
             Button("Прогулка / стоп",action:roam)
             Button("Угостить",action:feed)
             ForEach(ToolTarget.allCases.filter{$0 != .projectLink || availability[$0] == true}){target in
                 Button(target.title){openTool(target)}.disabled(availability[target] != true)
             }
             Button("Вернуть в угол",action:resetPosition)
             Button("Скрыть питомца",action:hideMascot)
             Button("Завершить Happy Mac",action:quit)
         }
    }
}
final class AppDelegate:NSObject,NSApplicationDelegate,NSWindowDelegate,NSMenuDelegate {
    private let state=CompanionState()
    private var window:NSWindow?
    private var observations=Set<AnyCancellable>()
    private var mascot:NSPanel?
    private let optionalMascotArt=NSImage(contentsOf:AppLocator.defaultWorkspace.appendingPathComponent("Companion.png"))
    private var screenObserver:NSObjectProtocol?
    private var mascotMenuItem:NSMenuItem?
    private var statusItem:NSStatusItem?
    private var statusToggle:NSMenuItem?
    private var occlusionObserver:NSObjectProtocol?
    private var motionObserver:NSObjectProtocol?
    private var dashboardOcclusionObserver:NSObjectProtocol?
    private var statusGlance:NSMenuItem?
    private var statusTimerItem:NSMenuItem?
    private var reactionArbiter=CompanionReactionArbiter()
    private var lastScreenCount=0
    private let motion=MascotMotion()
    private var motionTimer:Timer?
    private var motionToken=0
    private var frameToken=0
    private var currentPose:String?
    private var currentFrameIndex=0
    private var idleLoops=0
    private var idleUsingRest=false
    private var glanceAlternate=false
    private var reducedPose=false
    private var dragDirection:PetDragDirection?
    private var previousDragPoint:CGPoint?
    private var hoverDirection:Int?
    private lazy var atlas=PetAtlas(folder:AppLocator.defaultWorkspace.appendingPathComponent("CompanionAtlas",isDirectory:true))
    private var sleepObserver:NSObjectProtocol?
    private var wakeObserver:NSObjectProtocol?
    private var manualSleepItem:NSMenuItem?
    private var trainingItem:NSMenuItem?
    private var workingItem:NSMenuItem?
    private var focusItem:NSMenuItem?
    private var trashItem:NSMenuItem?
    private var roamTimer:Timer?
    private var roamDirection:PetDragDirection?
    private var roamStart:CGFloat?
    private var roamFrame:CGRect?
    private var dragStart:CGPoint?
    private var dragOrigin:CGPoint?
    private var position=MascotPosition(x:UserDefaults.standard.double(forKey:"desktopMascotX"),y:UserDefaults.standard.double(forKey:"desktopMascotY"))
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
        let host=NSHostingController(rootView:CompanionView(state:state,motion:motion));host.sizingOptions=[]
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
        state.roamAction={[weak self] in self?.toggleRoam(nil)}
        state.feedAction={[weak self] in self?.feedPet(nil)}
        state.seasonal.reminderDue={[weak self] in self?.state.signal("Напоминание питомца",reaction:.ownReminder)}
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
        configureStatusItem()
        occlusionObserver=NotificationCenter.default.addObserver(forName:NSWindow.didChangeOcclusionStateNotification,object:pet,queue:.main){[weak self] _ in self?.updateMotion();self?.updatePresentation()}
        dashboardOcclusionObserver=NotificationCenter.default.addObserver(forName:NSWindow.didChangeOcclusionStateNotification,object:window,queue:.main){[weak self] _ in self?.updatePresentation()}
        motionObserver=NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,object:nil,queue:.main){[weak self] _ in self?.updateMotion();self?.refreshSeasonal()}
        updateMascotArt(state.art)
        state.$art.dropFirst().receive(on:RunLoop.main).sink{[weak self] art in self?.updateMascotArt(art)}.store(in:&observations)
        state.$availability.dropFirst().receive(on:RunLoop.main).sink{[weak self] _ in guard let self else{return};self.updateMascotArt(self.state.art)}.store(in:&observations)
        state.$eventReaction.dropFirst().compactMap{$0}.receive(on:RunLoop.main).sink{[weak self] event in self?.react(event)}.store(in:&observations)
        state.$eventText.removeDuplicates().receive(on:RunLoop.main).sink{[weak self] text in
            guard let self else{return}
            if self.presentedPet() && CompanionToastPolicy.canShowOnMascot(self.state.eventReaction) && self.allowsReaction(self.state.eventReaction) {
                self.motion.noticeIcon=CompanionToastPolicy.icon(self.state.eventReaction);self.motion.noticeText=text
            } else {self.motion.noticeText=""}
            self.refreshSeasonal()
        }.store(in:&observations)
        state.$battery.map{($0.percent ?? 100)<=15 && !$0.charging}.removeDuplicates().receive(on:RunLoop.main).sink{[weak self] _ in self?.updateMotion();self?.refreshSeasonal()}.store(in:&observations)
        state.$manualSleep.removeDuplicates().receive(on:RunLoop.main).sink{[weak self] _ in self?.updateMotion();self?.refreshSeasonal()}.store(in:&observations)
        state.$focused.removeDuplicates().receive(on:RunLoop.main).sink{[weak self] _ in self?.updateMotion();self?.refreshSeasonal()}.store(in:&observations)
        state.$music.map{$0.playing}.removeDuplicates().receive(on:RunLoop.main).sink{[weak self] _ in self?.updateMotion()}.store(in:&observations)
        state.$focusEnabled.removeDuplicates().receive(on:RunLoop.main).sink{UserDefaults.standard.set($0,forKey:"desktopMascotFocusEnabled")}.store(in:&observations)
        state.$showMusic.removeDuplicates().receive(on:RunLoop.main).sink{UserDefaults.standard.set($0,forKey:"desktopMascotMusicEnabled")}.store(in:&observations)
        state.$music.map{$0.playing}.removeDuplicates().receive(on:RunLoop.main).sink{UserDefaults.standard.set($0,forKey:"desktopMascotMusicPlaying")}.store(in:&observations)
        state.$trashWatch.removeDuplicates().receive(on:RunLoop.main).sink{UserDefaults.standard.set($0,forKey:"desktopMascotTrashEnabled")}.store(in:&observations)
        state.$routine.removeDuplicates().receive(on:RunLoop.main).sink{[weak self] _ in self?.updateMotion()}.store(in:&observations)
        state.$deadline.removeDuplicates().receive(on:RunLoop.main).sink{[weak self] _ in self?.refreshSeasonal()}.store(in:&observations)
        state.$now.receive(on:RunLoop.main).sink{[weak self] _ in self?.refreshSeasonal()}.store(in:&observations)
        state.seasonal.$settings.receive(on:RunLoop.main).sink{[weak self] _ in
            guard let self else{return}
            if !self.state.dashboardPulsePermitted(self.state.eventReaction){self.state.eventPulse=false}
            if !self.state.seasonal.settings.playbackSway{self.motion.swayAngle=0}
            if !self.allowsReaction(self.motion.reaction){self.motion.reaction=nil;self.motionToken+=1;self.updateMotion()}
            if !self.allowsReaction(self.state.eventReaction){self.motion.noticeText=""}
            self.refreshSeasonal()
        }.store(in:&observations)
        state.$now.map{[weak self] date in self?.state.routinePose(at:date)}.removeDuplicates().receive(on:RunLoop.main).sink{[weak self] _ in self?.updateMotion()}.store(in:&observations)
        state.$trainingUntil.removeDuplicates().receive(on:RunLoop.main).sink{[weak self] _ in self?.updateMotion();self?.refreshSeasonal()}.store(in:&observations)
        state.$manualWorking.removeDuplicates().receive(on:RunLoop.main).sink{[weak self] _ in self?.updateMotion();self?.refreshSeasonal()}.store(in:&observations)
        state.$now.map{[weak self] _ in self?.state.workingActive ?? false}.removeDuplicates().receive(on:RunLoop.main).sink{[weak self] _ in self?.updateMotion()}.store(in:&observations)
        sleepObserver=NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.willSleepNotification,object:nil,queue:.main){[weak self] _ in
            self?.stopMotion();self?.state.setPresentationVisible(false)
            self?.state.seasonal.refresh(now:Date(),surface:nil,eligible:false,reduceMotion:true)
            self?.state.seasonal.cancelNetwork()
        }
        wakeObserver=NSWorkspace.shared.notificationCenter.addObserver(forName:NSWorkspace.didWakeNotification,object:nil,queue:.main){[weak self] _ in
            self?.layoutMascot();self?.updatePresentation();self?.greetAfterShow()
        }
        UserDefaults.standard.set(atlas != nil,forKey:"desktopMascotAtlasLoaded")
        UserDefaults.standard.set(atlas?.stateCount ?? 0,forKey:"desktopMascotAtlasStates")
        state.$desktopMascot.dropFirst().receive(on:RunLoop.main).sink{[weak self] enabled in
            self?.layoutMascot()
            if enabled {self?.greetAfterShow()}
        }.store(in:&observations)
        lastScreenCount=NSScreen.screens.count
        screenObserver=NotificationCenter.default.addObserver(forName:NSApplication.didChangeScreenParametersNotification,object:nil,queue:.main){[weak self] _ in
            guard let self else{return}
            self.stopRoam(update:false)
            if self.dragStart != nil {self.endDrag()}
            self.layoutMascot()
            let count=NSScreen.screens.count
            if self.lastScreenCount>0,count>0,count != self.lastScreenCount {self.state.signal("Дисплеи · "+String(count),reaction:.display)}
            self.lastScreenCount=count
        }
        layoutMascot()
        // Hidden preference is respected: menu/Dock entry restores the pet or dashboard.
    }
    private func updateMascotArt(_ art:NSImage?){
        guard let mascot else{return}
        let view=DesktopMascotView(art:optionalMascotArt ?? art,motion:motion,seasonal:state.seasonal,openControls:{[weak self] in self?.show(nil)},
                                  hideMascot:{[weak self] in self?.state.desktopMascot=false},
                                  quit:{NSApp.terminate(nil)},
                                  lookChanged:{[weak self] inside in self?.updateLook(inside)},
                                  dragChanged:{[weak self] in self?.dragMascot()},
                                  dragEnded:{[weak self] in self?.endDrag()},
                                  resetPosition:{[weak self] in self?.resetMascot(nil)},
                                  toggleTimer:{[weak self] in self?.state.toggleTimer()},
                                  toggleSleep:{[weak self] in self?.state.manualSleep.toggle()},
                                  toggleTraining:{[weak self] in self?.state.toggleTraining()},
                                  toggleWorking:{[weak self] in self?.state.toggleWorking()},
                                  roam:{[weak self] in self?.toggleRoam(nil)},
                                  feed:{[weak self] in self?.feedPet(nil)},
                                  dismissNotice:{[weak self] in self?.state.dismissEvent()},
                                  openTool:{[weak self] target in self?.state.open(target)},availability:state.availability)
        let host=NSHostingController(rootView:view);host.sizingOptions=[]
        mascot.contentViewController=host
    }
    private func layoutMascot(){
        stopRoam(update:false)
        guard let mascot else{return}
        mascotMenuItem?.state=state.desktopMascot ? .on:.off
        statusToggle?.title=state.desktopMascot ? "Скрыть питомца":"Показать питомца"
        if state.desktopMascot,let screen=mascot.screen ?? NSScreen.main ?? NSScreen.screens.first {
            let frame=MascotPlacement.frame(visible:screen.visibleFrame,position:position)
            mascot.setFrame(frame,display:true)
            mascot.orderFrontRegardless()
            DispatchQueue.main.asyncAfter(deadline:.now()+0.3){[weak self] in
                guard let self,let panel=self.mascot else{return}
                let visible=self.state.desktopMascot && panel.isVisible && screen.visibleFrame.contains(panel.frame)
                UserDefaults.standard.set(visible,forKey:"desktopMascotVisibleConfirmed")
                UserDefaults.standard.set(self.optionalMascotArt != nil,forKey:"desktopMascotOptionalArtLoaded")
                UserDefaults.standard.set(self.position == .initial ? "bottom-left-above-Dock":"screen-relative",forKey:"desktopMascotAnchor")
                self.updateMotion();self.updatePresentation()
            }
        } else {
            mascot.orderOut(nil)
            stopMotion();updatePresentation()
            UserDefaults.standard.set(false,forKey:"desktopMascotVisibleConfirmed")
        }
    }
    private func configureStatusItem(){
        let item=NSStatusBar.system.statusItem(withLength:NSStatusItem.squareLength)
        item.autosaveName="PublicHappyMacCompanionDesktop"
        item.isVisible=true
        let image=NSImage(size:NSSize(width:16,height:16),flipped:false){_ in
            let rows=["111111111","100000001","101111101","101010101","101001101","101111101","100000001","111111111","001111100"]
            NSColor.black.setFill()
            for (r,line) in rows.enumerated(){for (c,pixel) in line.enumerated() where pixel=="1" {NSBezierPath(rect:NSRect(x:c+3,y:12-r,width:1,height:1)).fill()}}
            return true
        }
        image.isTemplate=true
        item.button?.image=image;item.button?.imagePosition = .imageOnly
        item.button?.toolTip="Happy Mac — показать или скрыть питомца"
        item.button?.setAccessibilityLabel("Happy Mac, меню питомца")
        let menu=NSMenu();menu.delegate=self;menu.autoenablesItems=false
        let glance=NSMenuItem(title:"Happy Mac",action:nil,keyEquivalent:"")
        glance.isEnabled=false;menu.addItem(glance);statusGlance=glance
        let toggle=NSMenuItem(title:"Скрыть питомца",action:#selector(toggleMascot(_:)),keyEquivalent:"")
        toggle.target=self;menu.addItem(toggle);statusToggle=toggle
        let controls=NSMenuItem(title:"Управление",action:#selector(show(_:)),keyEquivalent:"")
        controls.target=self;menu.addItem(controls)
        let timer=NSMenuItem(title:"Таймер 5 мин",action:#selector(toggleTimer(_:)),keyEquivalent:"")
        timer.target=self;menu.addItem(timer);statusTimerItem=timer
        let modes=NSMenuItem(title:"Режим таймера",action:nil,keyEquivalent:"")
        let modeMenu=NSMenu();modeMenu.autoenablesItems=false
        for preset in SessionPreset.allCases {
            let entry=NSMenuItem(title:preset.title,action:#selector(setSessionPreset(_:)),keyEquivalent:"")
            entry.tag=preset.rawValue;entry.target=self;modeMenu.addItem(entry)
        }
        modes.submenu=modeMenu;menu.addItem(modes)
        let resetTimer=NSMenuItem(title:"Сбросить таймер",action:#selector(resetSession(_:)),keyEquivalent:"")
        resetTimer.target=self;menu.addItem(resetTimer)
        let sleep=NSMenuItem(title:"Сон питомца",action:#selector(toggleSleep(_:)),keyEquivalent:"")
        sleep.target=self;menu.addItem(sleep);manualSleepItem=sleep
        let training=NSMenuItem(title:"Разминка 15 с",action:#selector(toggleTraining(_:)),keyEquivalent:"")
        training.target=self;menu.addItem(training);trainingItem=training
        let working=NSMenuItem(title:"Рабочий режим",action:#selector(toggleWorking(_:)),keyEquivalent:"")
        working.target=self;menu.addItem(working);workingItem=working
        let roam=NSMenuItem(title:"Прогулка / стоп",action:#selector(toggleRoam(_:)),keyEquivalent:"")
        roam.target=self;menu.addItem(roam)
        let feed=NSMenuItem(title:"Угостить питомца",action:#selector(feedPet(_:)),keyEquivalent:"")
        feed.target=self;menu.addItem(feed)
        let focus=NSMenuItem(title:"Связать сон с Фокусом",action:#selector(toggleFocus(_:)),keyEquivalent:"")
        focus.target=self;menu.addItem(focus);focusItem=focus
        let trash=NSMenuItem(title:"Реакция на пустую корзину",action:#selector(toggleTrash(_:)),keyEquivalent:"")
        trash.target=self;menu.addItem(trash);trashItem=trash
        let music=NSMenuItem(title:"Музыка и звук",action:#selector(show(_:)),keyEquivalent:"")
        music.target=self;menu.addItem(music)
        for target in ToolTarget.allCases {
            let item=NSMenuItem(title:target.title,action:#selector(openTool(_:)),keyEquivalent:"")
            item.target=self;item.representedObject=target.rawValue
            item.isHidden=target == .projectLink && state.availability[target] != true
            menu.addItem(item)
        }
        let reset=NSMenuItem(title:"Вернуть в угол",action:#selector(resetMascot(_:)),keyEquivalent:"")
        reset.target=self;menu.addItem(reset)
        menu.addItem(.separator());menu.addItem(withTitle:"Завершить Happy Mac",action:#selector(NSApplication.terminate(_:)),keyEquivalent:"")
        item.menu=menu;statusItem=item
        UserDefaults.standard.set(item.isVisible,forKey:"desktopMascotMenuRegistered")
    }
    func menuWillOpen(_ menu:NSMenu){
        statusGlance?.title=state.battery.explanation+" · "+state.network.label
        statusTimerItem?.title=state.running ? "Пауза · "+state.countdown:(state.pausedSeconds != nil ? "Продолжить · "+state.countdown:"Старт · "+state.preset.title)
        for group in menu.items where group.title=="Режим таймера" {
            for entry in group.submenu?.items ?? [] {
                entry.isEnabled = !state.sessionActive
                entry.state=entry.tag==state.preset.rawValue ? .on:.off
            }
        }
        manualSleepItem?.state=state.manualSleep ? .on:.off
        trainingItem?.title=state.trainingActive ? "Остановить разминку":"Разминка 15 с"
        workingItem?.state=state.manualWorking ? .on:.off
        focusItem?.state=state.focusEnabled ? .on:.off
        focusItem?.toolTip=state.focusMessage
        trashItem?.state=state.trashWatch ? .on:.off
        trashItem?.toolTip=state.trashMessage
        for item in menu.items {
            if let raw=item.representedObject as? String,let target=ToolTarget(rawValue:raw){
                item.isEnabled=state.availability[target] == true
                item.isHidden=target == .projectLink && state.availability[target] != true
            }
        }
    }
    @objc func openTool(_ sender:NSMenuItem){
        guard let raw=sender.representedObject as? String,let target=ToolTarget(rawValue:raw) else{return}
        state.open(target)
    }
    @objc func toggleTimer(_ sender:Any?){state.toggleTimer()}
    @objc func setSessionPreset(_ sender:NSMenuItem){if let preset=SessionPreset(rawValue:sender.tag){state.selectPreset(preset)}}
    @objc func resetSession(_ sender:Any?){state.resetTimer()}
    @objc func toggleSleep(_ sender:Any?){state.manualSleep.toggle()}
    @objc func toggleTraining(_ sender:Any?){state.toggleTraining()}
    @objc func toggleWorking(_ sender:Any?){state.toggleWorking()}
    @objc func toggleFocus(_ sender:Any?){state.setFocusSharing(!state.focusEnabled)}
    @objc func toggleTrash(_ sender:Any?){state.setTrashWatch(!state.trashWatch)}
    @objc func resetMascot(_ sender:Any?){
        position = .initial
        UserDefaults.standard.set(0.0,forKey:"desktopMascotX")
        UserDefaults.standard.set(0.0,forKey:"desktopMascotY")
        layoutMascot()
    }
    private func updatePresentation(){
        let petVisible=mascot.map{$0.isVisible && $0.occlusionState.contains(.visible)} ?? false
        let dashboardVisible=window.map{$0.isVisible && $0.occlusionState.contains(.visible)} ?? false
        state.setPresentationVisible((state.desktopMascot && petVisible) || dashboardVisible)
        if !dashboardVisible{state.seasonal.cancelNetwork()}
        refreshSeasonal()
    }
    private func refreshSeasonal(){
        let surface:SeasonalSurface? = presentedPet() ? .desktop :
            ((window?.isVisible==true && window?.occlusionState.contains(.visible)==true) ? .dashboard:nil)
        let calm=dragStart==nil && roamTimer==nil && !state.resting && !state.lowBattery && !state.workingActive &&
            !state.trainingActive && !state.sessionActive && motion.reaction==nil && state.eventReaction==nil
        state.seasonal.refresh(now:Date(),surface:surface,eligible:calm,
            reduceMotion:NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
    }
    private func presentedPet()->Bool {
        guard let pet=mascot else{return false}
        return state.desktopMascot && pet.isVisible && pet.occlusionState.contains(.visible)
    }
    private func reactionPose(_ event:CompanionReaction?)->String? {
        guard let event else{return nil}
        switch event {
        case .timerDone,.playWin:return "celebrate"
        case .treat:return "wave"
        case .trash:return "trashEmpty"
        case .power:return state.battery.charging ? "celebrate":"wave"
        case .network:return state.network == .connected ? "wave":"sad"
        case .music:return state.music.playing ? "wave":"rest"
        case .musicPlay,.musicTrack:return "wave"
        case .musicPause,.brightnessDown:return "rest"
        case .brightnessUp:return "wave"
        case .ownReminder:return "wave"
        case .timer,.output,.display,.other:return "wave"
        }
    }
    private func greetAfterShow(){
        DispatchQueue.main.asyncAfter(deadline:.now()+0.5){[weak self] in
            guard let self,self.presentedPet(),!self.state.resting,!self.state.lowBattery,
                  !self.state.trainingActive,!self.state.workingActive,self.state.seasonal.pulse==nil else{return}
            self.react(.other)
        }
    }
    private func allowsReaction(_ event:CompanionReaction?)->Bool{
        SeasonalReactionVisibility.allowed(event,settings:state.seasonal.settings)
    }
    private func react(_ event:CompanionReaction){
        let blocked=dragStart != nil || roamTimer != nil || state.resting || state.lowBattery || state.workingActive || state.trainingActive
        guard allowsReaction(event),reactionArbiter.accept(event,now:ProcessInfo.processInfo.systemUptime,visible:presentedPet(),blocked:blocked) else{return}
        motionToken+=1;let token=motionToken
        motion.bob=false;motion.reaction=event
        updateMotion();refreshSeasonal()
        DispatchQueue.main.asyncAfter(deadline:.now()+1.1){[weak self] in
            guard let self,self.motionToken==token else{return}
            self.motion.reaction=nil;self.updateMotion();self.refreshSeasonal()
        }
    }
    private func stopFrameTimer(){
        motionTimer?.invalidate();motionTimer=nil;frameToken+=1
    }
    private func setAnimationDiagnostic(_ running:Bool){
        if UserDefaults.standard.bool(forKey:"desktopMascotAnimationRunning") != running {
            UserDefaults.standard.set(running,forKey:"desktopMascotAnimationRunning")
        }
    }
    private func updateLook(_ inside:Bool){
        // Only local hover events on the pet; no global monitoring.
        if inside,roamTimer != nil {stopRoam()}
        let next:Int?
        if inside,dragStart==nil,let panel=mascot {
            let point=NSEvent.mouseLocation
            next=PetPosePolicy.lookIndex(dx:point.x-panel.frame.midX,dy:point.y-panel.frame.midY)
        } else {next=nil}
        if hoverDirection != next {hoverDirection=next;updateMotion()}
    }
    private func updateMotion(){
        guard presentedPet() else{stopMotion();return}
        let reduce=NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if (state.resting || state.lowBattery || state.workingActive || state.trainingActive || dragStart != nil),motion.reaction != nil {
            motionToken+=1;motion.reaction=nil
        }
        if roamTimer != nil && !canRoam {stopRoam();return}
        let pose=PetPosePolicy.pose(drag:dragDirection,lowBattery:state.lowBattery,reaction:reactionPose(motion.reaction),sleep:state.resting,musicPlaying:state.showMusic && state.music.playing,training:state.trainingActive,working:state.workingActive,breakActive:state.breakActive,roam:roamDirection,routine:state.routinePose(at:state.now))
        if motion.pose != pose {motion.pose=pose}
        if UserDefaults.standard.string(forKey:"desktopMascotCurrentPose") != pose {
            UserDefaults.standard.set(pose,forKey:"desktopMascotCurrentPose")
        }
        if !reduce,(pose=="idle" || pose=="musicIdle"),let direction=hoverDirection,let atlas,let look=atlas.lookFrame(direction) {
            let key="look-"+String(direction)
            if currentPose != key {stopFrameTimer();currentPose=key;reducedPose=false;motion.swayAngle=0;motion.frame=look}
            setAnimationDiagnostic(false)
            return
        }
        if let atlas,let sequence=atlas.sequence(pose) {
            guard currentPose != pose || reducedPose != reduce else{return}
            stopFrameTimer();currentPose=pose;currentFrameIndex=0;reducedPose=reduce
            idleLoops=0;idleUsingRest=false
            motion.bob=false;motion.swayAngle=0
            motion.frame=atlas.frame(sequence.frames[0])
            guard !reduce,sequence.frames.count>1 else{setAnimationDiagnostic(false);return}
            scheduleFrame(pose:pose,sequence:sequence,atlas:atlas)
            return
        }
        // Safe static fallback if the approved sprite atlas is absent.
        if currentPose != pose || reducedPose != reduce {stopFrameTimer();currentPose=pose;reducedPose=reduce;motion.frame=nil}
        guard !reduce,(pose=="idle" || pose=="musicIdle"),dragStart==nil,motion.reaction==nil else{setAnimationDiagnostic(false);return}
        guard motionTimer==nil else{return}
        let timer=Timer(timeInterval:7.5,repeats:true){[weak self] _ in
            guard let self,self.presentedPet(),(self.currentPose=="idle" || self.currentPose=="musicIdle"),self.dragStart==nil,!NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else{self?.stopMotion();return}
            self.motion.bob=true
            DispatchQueue.main.asyncAfter(deadline:.now()+0.48){[weak self] in self?.motion.bob=false}
        }
        timer.tolerance=1;RunLoop.main.add(timer,forMode:.common);motionTimer=timer;setAnimationDiagnostic(true)
    }
    private func renderAtlasFrame(pose:String,sequence:PetAtlasSequence,atlas:PetAtlas){
        motion.frame=atlas.frame(sequence.frames[currentFrameIndex])
        // An artistic sway tied to verified playback state (not musical BPM).
        let nextAngle=pose=="musicIdle" && state.seasonal.settings.playbackSway ? sin(Double(currentFrameIndex)*Double.pi/3)*1.8 : 0
        if motion.swayAngle != nextAngle {motion.swayAngle=nextAngle}
    }
    private func idleGlance(atlas:PetAtlas){
        glanceAlternate.toggle()
        motion.swayAngle=0
        if let glance=atlas.lookFrame(glanceAlternate ? 4:12){motion.frame=glance}
        let token=frameToken
        let timer=Timer(timeInterval:0.65,repeats:false){[weak self] _ in
            guard let self,self.frameToken==token,self.currentPose=="idle" else{return}
            self.motionTimer=nil
            guard self.presentedPet(),!NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else{self.updateMotion();return}
            guard let idle=atlas.sequence("idle") else{return}
            self.idleUsingRest=false;self.idleLoops=0;self.currentFrameIndex=0
            self.renderAtlasFrame(pose:"idle",sequence:idle,atlas:atlas)
            self.scheduleFrame(pose:"idle",sequence:idle,atlas:atlas)
        }
        timer.tolerance=0.07;RunLoop.main.add(timer,forMode:.common);motionTimer=timer;setAnimationDiagnostic(true)
    }
    private func scheduleFrame(pose:String,sequence:PetAtlasSequence,atlas:PetAtlas){
        let token=frameToken
        let timingState=(pose=="idle" && idleUsingRest) ? "rest":pose
        let delay=PetPosePolicy.interval(state:timingState,durationMs:sequence.frames[currentFrameIndex].durationMs)
        let timer=Timer(timeInterval:delay,repeats:false){[weak self] _ in
            guard let self,self.frameToken==token,self.currentPose==pose else{return}
            self.motionTimer=nil
            guard self.presentedPet(),!NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else{self.updateMotion();return}
            let next=self.currentFrameIndex+1
            if next>=sequence.frames.count {
                if pose=="idle" {
                    if self.idleUsingRest {self.idleGlance(atlas:atlas);return}
                    self.idleLoops+=1
                    if self.idleLoops>=2,let rest=atlas.sequence("rest") {
                        self.idleUsingRest=true;self.currentFrameIndex=0
                        self.renderAtlasFrame(pose:pose,sequence:rest,atlas:atlas)
                        self.scheduleFrame(pose:pose,sequence:rest,atlas:atlas)
                        return
                    }
                }
                if pose=="working" {
                    let pause=Timer(timeInterval:1.8,repeats:false){[weak self] _ in
                        guard let self,self.frameToken==token,self.currentPose==pose,self.presentedPet(),!NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else{return}
                        self.motionTimer=nil;self.currentFrameIndex=0
                        self.renderAtlasFrame(pose:pose,sequence:sequence,atlas:atlas)
                        self.scheduleFrame(pose:pose,sequence:sequence,atlas:atlas)
                    }
                    pause.tolerance=0.2;RunLoop.main.add(pause,forMode:.common);self.motionTimer=pause
                    return
                }
                guard sequence.loop else{self.setAnimationDiagnostic(false);return}
                self.currentFrameIndex=0
            } else {self.currentFrameIndex=next}
            self.renderAtlasFrame(pose:pose,sequence:sequence,atlas:atlas)
            self.scheduleFrame(pose:pose,sequence:sequence,atlas:atlas)
        }
        timer.tolerance=min(0.1,delay*0.12)
        RunLoop.main.add(timer,forMode:.common);motionTimer=timer;setAnimationDiagnostic(true)
    }
    private func stopMotion(){
        reactionArbiter.clear()
        stopRoam(update:false);stopFrameTimer();motionToken+=1;currentPose=nil;hoverDirection=nil
        if motion.bob {motion.bob=false}
        if motion.reaction != nil {motion.reaction=nil}
        if motion.frame != nil {motion.frame=nil}
        if !motion.noticeText.isEmpty {motion.noticeText=""}
        if motion.swayAngle != 0 {motion.swayAngle=0}
        setAnimationDiagnostic(false)
    }
    private func dragMascot(){
        guard let mascot,state.desktopMascot else{return}
        stopRoam(update:false);state.stopRoutine()
        let point=NSEvent.mouseLocation
        if dragStart==nil {
            dragStart=point;dragOrigin=mascot.frame.origin;previousDragPoint=point
            dragDirection = .stationary;hoverDirection=nil;motion.reaction=nil;motionToken+=1
            refreshSeasonal()
        }
        if let previous=previousDragPoint {
            let dx=point.x-previous.x,dy=point.y-previous.y
            if abs(dx)>=1 {dragDirection=dx<0 ? .left:.right}
            else if abs(dy)>=1 {dragDirection = .stationary}
        }
        previousDragPoint=point
        guard let start=dragStart,let origin=dragOrigin,let screen=NSScreen.screens.first(where:{$0.frame.contains(point)}) ?? mascot.screen else{return}
        let proposed=CGPoint(x:origin.x+point.x-start.x,y:origin.y+point.y-start.y)
        let size=MascotPlacement.frame(visible:screen.visibleFrame).size
        mascot.setFrame(MascotPlacement.clamp(origin:proposed,visible:screen.visibleFrame,size:size),display:true)
        updateMotion()
    }
    private func endDrag(){
        guard dragStart != nil else{return}
        dragStart=nil;dragOrigin=nil;previousDragPoint=nil;dragDirection=nil
        if let mascot,let screen=mascot.screen ?? NSScreen.main {
            position=MascotPlacement.position(frame:mascot.frame,visible:screen.visibleFrame)
            UserDefaults.standard.set(position.x,forKey:"desktopMascotX")
            UserDefaults.standard.set(position.y,forKey:"desktopMascotY")
            UserDefaults.standard.set(position == .initial ? "bottom-left-above-Dock":"screen-relative",forKey:"desktopMascotAnchor")
        }
        updateMotion();refreshSeasonal()
    }
    private var canRoam:Bool {
        presentedPet() && dragStart==nil && !state.resting && !state.lowBattery && !state.workingActive && !state.sessionActive && !state.trainingActive && !state.routineActive && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }
    @objc func feedPet(_ sender:Any?){
        guard presentedPet(),!state.resting,!state.lowBattery else{return}
        state.signal("Питомец получил угощение",reaction:.treat)
    }
    @objc func toggleRoam(_ sender:Any?){
        if roamTimer != nil{stopRoam();return}
        guard canRoam,let panel=mascot,let screen=panel.screen else{state.message="Прогулка недоступна во время сна, работы или ограничений движения.";return}
        let origin=panel.frame
        let travel=PetRoamPolicy.distance(origin:origin,visible:screen.visibleFrame)
        guard abs(travel)>=24 else{return}
        roamFrame=origin;roamStart=CGFloat(ProcessInfo.processInfo.systemUptime)
        let timer=Timer(timeInterval:0.1,repeats:true){[weak self] _ in
            guard let self,let panel=self.mascot,let start=self.roamStart,let frame=self.roamFrame,self.canRoam else{self?.stopRoam();return}
            let elapsed=CGFloat(ProcessInfo.processInfo.systemUptime)-start
            if elapsed>=6 {panel.setFrame(frame,display:true);self.stopRoam();return}
            let offset=PetRoamPolicy.offset(elapsed:elapsed,distance:travel)
            let movingRight=(elapsed<3) == (travel>0)
            self.roamDirection=movingRight ? .right:.left
            panel.setFrameOrigin(NSPoint(x:frame.minX+offset,y:frame.minY))
            self.updateMotion()
        }
        timer.tolerance=0.02;RunLoop.main.add(timer,forMode:.common);roamTimer=timer
    }
    private func stopRoam(update:Bool=true){
        guard roamTimer != nil else{return}
        roamTimer?.invalidate();roamTimer=nil;roamDirection=nil;roamStart=nil;roamFrame=nil
        if let panel=mascot,let screen=panel.screen{
            position=MascotPlacement.position(frame:panel.frame,visible:screen.visibleFrame)
            UserDefaults.standard.set(position.x,forKey:"desktopMascotX");UserDefaults.standard.set(position.y,forKey:"desktopMascotY")
        }
        if update{updateMotion()}
    }
    @objc func toggleMascot(_ sender:Any?){state.desktopMascot.toggle()}
    @objc func show(_ sender:Any?) {
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps:true)
        DispatchQueue.main.async{[weak self] in self?.updatePresentation()}
    }
    @objc func hide(_ sender:Any?) {window?.orderOut(nil);updatePresentation()}
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows:Bool)->Bool {
        show(nil);return true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool {false}
    func applicationWillTerminate(_ note:Notification){
        state.seasonal.cancelNetwork()
        state.seasonal.refresh(now:Date(),surface:nil,eligible:false,reduceMotion:true)
        stopMotion()
        UserDefaults.standard.set(false,forKey:"desktopMascotVisibleConfirmed")
        UserDefaults.standard.set(false,forKey:"desktopMascotMenuRegistered")
        if let statusItem {NSStatusBar.system.removeStatusItem(statusItem)}
        if let screenObserver {NotificationCenter.default.removeObserver(screenObserver)}
        if let occlusionObserver {NotificationCenter.default.removeObserver(occlusionObserver)}
        if let dashboardOcclusionObserver {NotificationCenter.default.removeObserver(dashboardOcclusionObserver)}
        if let motionObserver {NSWorkspace.shared.notificationCenter.removeObserver(motionObserver)}
        if let sleepObserver {NSWorkspace.shared.notificationCenter.removeObserver(sleepObserver)}
        if let wakeObserver {NSWorkspace.shared.notificationCenter.removeObserver(wakeObserver)}
    }
}
func selfTest()->Bool {
    let path=URL(fileURLWithPath:"/nonexistent-companion-test-workspace",isDirectory:true)
    let state=CompanionState(startClock:false,preferences:nil,testWorkspace:path,loadArt:false)
    let visible=CGRect(x:0,y:56,width:1352,height:793)
    let pet=MascotPlacement.frame(visible:visible)
    let secondary=CGRect(x:1352,y:100,width:1024,height:700)
    guard PetRoutine.allCases.count==7,PetRoutine.desk.timerPreset == .deepWork,PetRoutine.focus.timerPreset == .focus,PetRoutine.breakTime.timerPreset == .shortBreak,
          CustomPetScenario.cleanName("  Test  ")=="Test",CustomPetScenario.cleanName("bad\nname")==nil,CustomPetScenario.cleanName(String(repeating:"x",count:33))==nil,
          !state.focusEnabled,!state.trashWatch,!state.manualSleep,
          PetRoutine.exercise.pose(at:0)=="wave",PetRoutine.exercise.pose(at:1)=="running",PetRoutine.exercise.pose(at:4)=="jump",PetRoutine.exercise.pose(at:5)=="rest",PetRoutine.exercise.pose(at:9)==nil,
          PetRoutine.nap.pose(at:5)=="sleep",PetRoutine.desk.pose(at:3)=="review",PetRoutine.greeting.pose(at:3)==nil,
          PetPosePolicy.pose(drag:nil,lowBattery:false,reaction:nil,sleep:false,routine:"jump")=="jump",
          PetPosePolicy.pose(drag:nil,lowBattery:true,reaction:nil,sleep:false,routine:"jump")=="lowBattery",
          PetPosePolicy.pose(drag:nil,lowBattery:false,reaction:"wave",sleep:false,routine:"jump")=="wave",
          CompanionToastPolicy.canShowOnMascot(.timerDone),CompanionToastPolicy.canShowOnMascot(.playWin),!CompanionToastPolicy.canShowOnMascot(.music),!CompanionToastPolicy.canShowOnMascot(.network),
          PixelGame.matches([1,2,3],[1,2]),!PixelGame.matches([1,2,3],[1,3]),!PixelGame.matches([1],[1,2]),
          PetRoamPolicy.offset(elapsed:0,distance:120)==0,PetRoamPolicy.offset(elapsed:3,distance:120)==120,PetRoamPolicy.offset(elapsed:6,distance:120)==0,
          PetRoamPolicy.distance(origin:pet,visible:visible)>0,
          PetPosePolicy.pose(drag:nil,lowBattery:false,reaction:nil,sleep:false,roam:.right)=="runRight",
          visible.contains(pet),pet.minX==12,pet.minY==68,pet.width==112,pet.height==122,
          secondary.contains(MascotPlacement.frame(visible:secondary)),state.desktopMascot,
          !MascotPlacement.isDrag(4),MascotPlacement.isDrag(5),
          visible.contains(MascotPlacement.clamp(origin:CGPoint(x:-500,y:5000),visible:visible,size:pet.size)),
          MascotPlacement.position(frame:MascotPlacement.frame(visible:visible,position:MascotPosition(x:0.5,y:0.75)),visible:visible)==MascotPosition(x:0.5,y:0.75),
          MascotPosition(x:-5,y:9)==MascotPosition(x:0,y:1),
          MascotMotionPolicy.shouldAnimate(enabled:true,visible:true,unoccluded:true,reduceMotion:false,dragging:false),
          !MascotMotionPolicy.shouldAnimate(enabled:true,visible:false,unoccluded:true,reduceMotion:false,dragging:false),
          !MascotMotionPolicy.shouldAnimate(enabled:true,visible:true,unoccluded:false,reduceMotion:false,dragging:false),
          !MascotMotionPolicy.shouldAnimate(enabled:true,visible:true,unoccluded:true,reduceMotion:true,dragging:false),
          MascotMotionPolicy.shouldAnimate(enabled:true,visible:true,unoccluded:true,reduceMotion:false,dragging:true),
          PetPosePolicy.pose(drag:.left,lowBattery:true,reaction:"celebrate",sleep:true)=="draggingLeft",
          PetPosePolicy.pose(drag:.right,lowBattery:false,reaction:nil,sleep:false)=="draggingRight",
          PetPosePolicy.pose(drag:nil,lowBattery:true,reaction:"celebrate",sleep:true)=="lowBattery",
          PetPosePolicy.pose(drag:nil,lowBattery:false,reaction:"celebrate",sleep:true)=="celebrate",
          PetPosePolicy.pose(drag:nil,lowBattery:false,reaction:nil,sleep:true)=="sleep",
          PetPosePolicy.pose(drag:nil,lowBattery:false,reaction:nil,sleep:false)=="idle",
          PetPosePolicy.pose(drag:nil,lowBattery:false,reaction:nil,sleep:false,musicPlaying:true)=="musicIdle",
          PetPosePolicy.pose(drag:nil,lowBattery:false,reaction:nil,sleep:false,training:true,working:true)=="training",
          PetPosePolicy.pose(drag:nil,lowBattery:false,reaction:nil,sleep:false,working:true)=="working",
          PetPosePolicy.pose(drag:nil,lowBattery:true,reaction:nil,sleep:false,training:true)=="lowBattery",
          PetPosePolicy.pose(drag:nil,lowBattery:false,reaction:nil,sleep:true,training:true)=="sleep",
          PetPosePolicy.interval(state:"draggingLeft",durationMs:120)>=0.085,PetPosePolicy.interval(state:"draggingLeft",durationMs:120)<=0.110,
          PetPosePolicy.interval(state:"rest",durationMs:280)==0.28,
          PetPosePolicy.lookIndex(dx:0,dy:10)==0,PetPosePolicy.lookIndex(dx:10,dy:0)==4,
          PetPosePolicy.lookIndex(dx:0,dy:-10)==8,PetPosePolicy.lookIndex(dx:-10,dy:0)==12,PetPosePolicy.lookIndex(dx:0,dy:0)==nil,
          TrashTransition.emptied(previous:true,current:false),!TrashTransition.emptied(previous:nil,current:false),!TrashTransition.emptied(previous:true,current:nil),
          !state.floating && !state.showMusic,state.availability[.workspace]==true,state.availability[.projectLink]==false,
          state.chosenWorkFolder==nil,state.projectLinkURL==nil,state.availability[.studio]==false,state.availability[.island]==false,
          ToolTarget.workspace.title=="Работа",PetRoutine.desk.rawValue=="Работа",state.countdown=="05:00",!state.time().isEmpty else {return false}
    guard ProjectLinkPolicy.validated("https://example.invalid/project") != nil,
          ProjectLinkPolicy.validated("http://example.invalid/project")==nil,
          ProjectLinkPolicy.validated("https://user:pass@example.invalid/project")==nil,
          ProjectLinkPolicy.validated("https://example.invalid/project?token=x")==nil,
          ProjectLinkPolicy.validated("https://example.invalid/project#secret")==nil,
          ProjectLinkPolicy.folderPath(nil)==nil,
          state.saveProjectLink("https://example.invalid/project"),state.availability[.projectLink]==true,
          state.projectLinkURL?.host=="example.invalid",state.message=="Ссылка сохранена, не открыта" else{return false}
    state.open(.projectLink) // inert synthetic fixture
    state.clearProjectLink();guard state.projectLinkURL==nil,state.availability[.projectLink]==false else{return false}
    let mock=MusicReading.parse(state:"playing",name:"Test",artist:"Test",position:30,duration:120)
    guard mock.playing && mock.progress==0.25 && TrackCommand.playPause.rawValue=="playpause" else{return false}
    guard state.saveCustom(editing:nil,name:"Example",routine:.desk,timer:.deepWork),state.saveCustom(editing:nil,name:"Example 2",routine:.nap,timer:nil),state.customScenarios.count==2 else{return false}
    let firstID=state.customScenarios[0].id
    state.moveCustom(firstID,direction:1);guard state.customScenarios.last?.id==firstID else{return false}
    guard state.saveCustom(editing:firstID,name:"Edited",routine:.focus,timer:.focus),state.customScenarios.last?.name=="Edited" else{return false}
    state.deleteCustom(firstID);guard state.customScenarios.count==1 else{return false}
    var pairs=PairGame();pairs.begin(deck:[0,1,0,2,1,2])
    guard !pairs.tap(0),!pairs.tap(1),pairs.turns==1,!pairs.completed else{return false}
    guard !pairs.tap(2),!pairs.tap(0),pairs.matched.count==2 else{return false}
    _=pairs.tap(1);_=pairs.tap(4);_=pairs.tap(3);guard pairs.tap(5),pairs.completed,pairs.turns==4 else{return false}
    state.beginGame();guard state.gameShowing,state.gamePattern.count==3 else{return false}
    let pattern=state.gamePattern;state.beginGuess()
    pattern.forEach{state.guess($0)}
    guard state.gameLevel==4,state.eventReaction == .playWin else{return false}
    state.resetGame();guard state.gamePattern.isEmpty,state.gameLevel==3 else{return false}
    state.signal("Synthetic",reaction:.timerDone);state.signal("Synthetic",reaction:.timerDone)
    guard state.eventText=="Synthetic" else{return false}
    state.dismissEvent();guard state.eventText.isEmpty,state.eventReaction==nil,!state.eventPulse else{return false}
    state.toggleTraining()
    guard state.trainingActive else{return false}
    state.toggleTraining()
    guard !state.trainingActive else{return false}
    state.toggleWorking();guard state.workingActive else{return false};state.toggleWorking()
    state.toggleTimer()
    guard state.running && state.remaining>=299,state.eventReaction == .timer else{return false}
    state.toggleTimer()
    guard !state.running,state.pausedSeconds != nil,state.remaining>=299 else{return false}
    state.selectPreset(.deepWork);guard state.preset == .shortBreak else{return false}
    state.toggleTimer();guard state.running,state.breakActive,!state.workingActive else{return false}
    state.advanceSession(to:state.now.addingTimeInterval(301))
    guard state.sessionFinished,state.remaining==0,state.eventReaction == .timerDone else{return false}
    state.resetTimer();state.selectPreset(.focus);state.toggleTimer()
    guard state.running,state.workingActive,!state.breakActive,state.remaining>=1499 else{return false}
    state.resetTimer();state.selectPreset(.deepWork)
    guard state.remaining==3000 else{return false}
    state.selectPreset(.shortBreak)
    guard PetPosePolicy.pose(drag:nil,lowBattery:false,reaction:nil,sleep:false,breakActive:true)=="rest" else{return false}
    let suite="local.happymac.companion.test.\(UUID().uuidString)"
    guard let prefs=UserDefaults(suiteName:suite) else{return false}
    defer {prefs.removePersistentDomain(forName:suite)}
    let first=CompanionState(startClock:false,preferences:prefs,testWorkspace:path,loadArt:false)
    first.floating=true;first.desktopMascot=false;first.selectPreset(.focus)
    guard first.saveProjectLink("https://example.invalid/project") else{return false}
    guard first.saveCustom(editing:nil,name:"Persisted sample",routine:.desk,timer:.deepWork) else{return false}
    let again=CompanionState(startClock:false,preferences:prefs,testWorkspace:path,loadArt:false)
    guard again.floating && !again.desktopMascot && again.preset == .focus,again.customScenarios.count==1,again.customScenarios.first?.name=="Persisted sample" else{return false}
    guard again.projectLinkURL?.host=="example.invalid",again.availability[.projectLink]==true,again.chosenWorkFolder==nil else{return false}
    again.clearProjectLink()
    again.desktopMascot=true
    let last=CompanionState(startClock:false,preferences:prefs,testWorkspace:path,loadArt:false)
    guard last.desktopMascot,last.projectLinkURL==nil,last.availability[.projectLink]==false,last.chosenWorkFolder==nil else{return false}
    prefs.set(0.25,forKey:"desktopMascotX");prefs.set(0.75,forKey:"desktopMascotY")
    guard MascotPosition(x:prefs.double(forKey:"desktopMascotX"),y:prefs.double(forKey:"desktopMascotY"))==MascotPosition(x:0.25,y:0.75) else{return false}
    print("PASS: local clock, 5/25/50-minute countdown selection, pause/resume/reset and single completion after wake, transparent desktop mascot placement/default/persistence, drag threshold/clamp/normalized position persistence, visible-only sprite state priority and timing, Focus/trash default opt-in off and synthetic trash transition, local timer reaction, bounded roaming geometry, memory-game sequence and win/reset, local notice source filter and dismiss, seven approved pose scenarios, validated custom edit/reorder/delete and pair game, optional floating control-window preference persistence, generic project route, no default link or automatic open, disabled missing app links; synthetic Music progress and whitelisted command; no app/network launch or volume changes during test.")
    return true
}
if CommandLine.arguments.contains("--preview-test") {
    // Render the actual dashboard view using synthetic state and no preferences,
    // app delegate, visible windows, timers, permission requests or external actions.
    _ = NSApplication.shared
    NSApp.setActivationPolicy(.prohibited)
    let preview=CompanionState(startClock:false,preferences:nil,testWorkspace:URL(fileURLWithPath:"/nonexistent-companion-preview",isDirectory:true),loadArt:false)
    _=preview.saveCustom(editing:nil,name:"Synthetic scenario",routine:.focus,timer:.focus)
    preview.beginPairs()
    let host=NSHostingController(rootView:CompanionView(state:preview,settingsInitiallyExpanded:true,gamesInitiallyExpanded:true,customInitiallyExpanded:true))
    host.sizingOptions=[]
    let panel=NSWindow(contentRect:NSRect(x:0,y:0,width:326,height:535),styleMask:[.titled,.closable],backing:.buffered,defer:false)
    panel.isReleasedWhenClosed=false
    panel.appearance=NSAppearance(named:.darkAqua)
    panel.contentViewController=host
    panel.setContentSize(NSSize(width:326,height:535))
    func layout()->Bool {
        host.view.layoutSubtreeIfNeeded()
        guard host.view.bounds.width>300,host.view.bounds.height>500 else{return false}
        guard let rep=host.view.bitmapImageRepForCachingDisplay(in:host.view.bounds) else{return false}
        host.view.cacheDisplay(in:host.view.bounds,to:rep)
        return rep.pixelsWide>300 && rep.pixelsHigh>500 && !panel.isVisible
    }
    guard layout() else{exit(1)}
    preview.selectPreset(.focus);preview.toggleTimer()
    guard preview.workingActive,layout() else{exit(1)}
    preview.toggleTimer();guard preview.pausedSeconds != nil,layout() else{exit(1)}
    preview.resetTimer();preview.selectPreset(.shortBreak);preview.toggleTimer()
    guard preview.breakActive,layout() else{exit(1)}
    preview.resetTimer();preview.signal("Синтетическое уведомление",reaction:.timerDone);guard layout() else{exit(1)}
    preview.dismissEvent();guard preview.eventText.isEmpty,layout() else{exit(1)}
    preview.beginGame();guard preview.gameShowing,layout() else{exit(1)}
    let sample=preview.gamePattern;preview.beginGuess();guard !preview.gameShowing,layout() else{exit(1)}
    sample.forEach{preview.guess($0)};guard preview.gameLevel==4,layout() else{exit(1)}
    panel.close()
    let motion=MascotMotion();motion.noticeText="Таймер завершён";motion.noticeIcon="timer"
    let petHost=NSHostingController(rootView:DesktopMascotView(art:nil,motion:motion,seasonal:preview.seasonal,openControls:{},hideMascot:{},quit:{},lookChanged:{_ in},dragChanged:{},dragEnded:{},resetPosition:{},toggleTimer:{},toggleSleep:{},toggleTraining:{},toggleWorking:{},roam:{},feed:{},dismissNotice:{},openTool:{_ in},availability:[:]));petHost.sizingOptions=[]
    let petPanel=NSWindow(contentRect:NSRect(x:0,y:0,width:112,height:122),styleMask:[.borderless],backing:.buffered,defer:false)
    petPanel.isReleasedWhenClosed=false;petPanel.contentViewController=petHost;petPanel.setContentSize(NSSize(width:112,height:122));petHost.view.layoutSubtreeIfNeeded()
    guard let rep=petHost.view.bitmapImageRepForCachingDisplay(in:petHost.view.bounds),!petPanel.isVisible else{exit(1)}
    petHost.view.cacheDisplay(in:petHost.view.bounds,to:rep);petPanel.close()
    if CommandLine.arguments.contains("--preview-artifact"){
        let proof=CompanionState(startClock:false,preferences:nil,testWorkspace:URL(fileURLWithPath:"/nonexistent-companion-proof"),loadArt:false)
        proof.now=Date(timeIntervalSince1970:1_700_000_000);proof.battery=PowerStatus(percent:75,charging:false)
        proof.availability=Dictionary(uniqueKeysWithValues:ToolTarget.allCases.map{($0,false)})
        _=proof.saveCustom(editing:nil,name:"Пример сценария",routine:.desk,timer:.deepWork)
        proof.beginPairs()
        let proofHost=NSHostingController(rootView:CompanionView(state:proof,settingsInitiallyExpanded:true,gamesInitiallyExpanded:true,customInitiallyExpanded:true));proofHost.sizingOptions=[]
        let proofPanel=NSWindow(contentRect:NSRect(x:0,y:0,width:326,height:1450),styleMask:[.borderless],backing:.buffered,defer:false)
        proofPanel.isReleasedWhenClosed=false;proofPanel.contentViewController=proofHost;proofPanel.setContentSize(NSSize(width:326,height:1450));proofHost.view.layoutSubtreeIfNeeded()
        guard let proofRep=proofHost.view.bitmapImageRepForCachingDisplay(in:proofHost.view.bounds),!proofPanel.isVisible else{exit(1)}
        proofHost.view.cacheDisplay(in:proofHost.view.bounds,to:proofRep)
        guard let data=proofRep.representation(using:.png,properties:[:]) else{exit(1)}
        do{try data.write(to:URL(fileURLWithPath:FileManager.default.currentDirectoryPath).appendingPathComponent("Synthetic-Preview.png"),options:.atomic)}catch{exit(1)}
        proofPanel.close()
        print("Synthetic-Preview.png rendered: synthetic local state only, all disclosures opened.")
    }
    print("PASS: actual hidden 326×535 dashboard and 112×122 mascot render; scenarios, pair/custom/settings disclosures, dismissal and timer states; no visible window, stored preferences or external action.")
    exit(0)
}
if CommandLine.arguments.contains("--seasonal-preview"){exit(MainActor.assumeIsolated{seasonalPreview()} ? 0:1)}
if CommandLine.arguments.contains("--seasonal-test"){exit(seasonalSelfTest() ? 0:1)}
if CommandLine.arguments.contains("--charging-clock-preview"){exit(chargingClockPreview() ? 0:1)}
if CommandLine.arguments.contains("--self-test") {exit(selfTest() && seasonalSelfTest() && chargingClockTests() ? 0:1)}
let app=NSApplication.shared;let delegate=AppDelegate();app.delegate=delegate;app.run()
