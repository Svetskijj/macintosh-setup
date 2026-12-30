import Foundation

/// Playful local-only poses; no activity tracking or external events.
enum MobilePetMode: String, CaseIterable, Identifiable, Sendable {
    case automatic, exercise, work, rest, sleep
    var id:String { rawValue }
    var symbol:String {
        switch self {
        case .automatic:return "sparkles"
        case .exercise:return "figure.run"
        case .work:return "laptopcomputer"
        case .rest:return "cup.and.saucer"
        case .sleep:return "moon.zzz"
        }
    }
    var label:String {
        switch self {
        case .automatic:return "Автоматически"
        case .exercise:return "Тренировка питомца"
        case .work:return "Питомец работает"
        case .rest:return "Отдых питомца"
        case .sleep:return "Сон питомца"
        }
    }
}

enum MobilePetPose: String, Equatable, Sendable {
    case rest, sleep, lowBattery, happy, focus, waiting, exercise, work, idle, wave, jump
    var atlasKey: String {
        switch self {
        case .rest: return "rest"
        case .sleep: return "sleep"
        case .lowBattery: return "lowBattery"
        case .happy: return "celebrate"
        case .focus,.exercise: return "running"
        case .waiting: return "waiting"
        case .work: return "review"
        case .idle: return "idle"
        case .wave: return "wave"
        case .jump: return "jump"
        }
    }
    var label: String {
        switch self {
        case .rest: return "Отдых"
        case .sleep: return "Спит"
        case .lowBattery: return "Низкий заряд"
        case .happy: return "Всё хорошо"
        case .focus: return "Фокус"
        case .waiting: return "Нет сетевого пути"
        case .exercise:return "Играет в тренировку"
        case .work:return "Работает"
        case .idle:return "Бодрствует"
        case .wave:return "Привет!"
        case .jump:return "Прыгает"
        }
    }
    static func choose(active: Bool, level: Double?, charging: Bool, noNetwork: Bool, session: Session, mode: MobilePetMode = .automatic) -> Self {
        guard active else { return .sleep }
        if let level, level.isFinite, (0...1).contains(level), level < 0.15, !charging { return .lowBattery }
        if session.phase == .running { return session.kind == .focus ? .focus : .rest }
        switch mode {
        case .exercise:return .exercise
        case .work:return .work
        case .rest:return .rest
        case .sleep:return .sleep
        case .automatic:break
        }
        if charging || session.phase == .finished { return .happy }
        if noNetwork { return .waiting }
        return .idle
    }
}


// Pure, local-only gesture math. Clockwise from up, exact 16 authored
// direction bins; zero/noise/non-finite input has no gaze target.
enum PetMotionPolicy{
    static func allowed(visible:Bool,active:Bool,userEnabled:Bool,reduceMotion:Bool)->Bool{
        visible && active && userEnabled && !reduceMotion
    }
}
enum PetGaze {
    static func index(x:Double,y:Double)->Int? {
        guard x.isFinite,y.isFinite,hypot(x,y)>=4 else{return nil}
        let degrees=atan2(x,-y)*180/Double.pi
        return (Int((degrees/22.5).rounded())+16)%16
    }
    static func pixelOffset(index:Int?)->(x:Int,y:Int) {
        guard let index,(0..<16).contains(index) else{return (0,0)}
        let radians=Double(index)*Double.pi/8
        return (Int(sin(radians).rounded()),Int((-cos(radians)).rounded()))
    }
}
struct PetGestureGate {
    private var last:Int64?
    mutating func accept(now:Int64,active:Bool)->Bool{
        guard active,now>=0 else{return false}
        if let last,now<last || now-last<220{return false}
        last=now;return true
    }
    mutating func reset(){last=nil}
}
struct MobilePetSignals:Equatable {
    let active:Bool
    let level:Double?
    let charging:Bool?
    let noNetwork:Bool
    let session:Session
    let mode:MobilePetMode
    var critical:Bool{
        !active || ((level.map{$0.isFinite && (0...1).contains($0) && $0<0.15} ?? false) && charging != true) ||
        session.phase == .running || mode == .sleep
    }
    var baseline:MobilePetPose {
        // A completed timer is a one-shot edge, not a forever-celebration.
        if active,session.phase == .finished,mode == .automatic,charging != true,!critical {
            return noNetwork ? .waiting:.idle
        }
        return MobilePetPose.choose(active:active,level:level,charging:charging == true,noNetwork:noNetwork,session:session,mode:mode)
    }
}
/// Finite foreground feedback; higher-priority actual timer completion
/// overrides touch, which overrides charge. Critical persistent state wins.
struct MobilePetReactionMachine {
    private(set) var signals:MobilePetSignals?
    private(set) var transient:MobilePetPose?
    private(set) var deadline:Int64?
    private(set) var replay=0
    private var priority=0
    private var touchGate=PetGestureGate()
    var pose:MobilePetPose{transient ?? signals?.baseline ?? .idle}
    mutating func update(_ next:MobilePetSignals,now:Int64){
        let previous=signals;signals=next
        if !next.active || next.critical || previous?.mode != next.mode {clear()}
        guard next.active,!next.critical,let previous,previous.active else{return}
        if previous.session.id==next.session.id,previous.session.phase == .running,next.session.phase == .finished {
            offer(.happy,priority:3,duration:1500,now:now)
        }else if previous.charging == false,next.charging == true {
            offer(.happy,priority:1,duration:1100,now:now)
        }
    }
    @discardableResult mutating func gesture(_ kind:PetLocalGesture,now:Int64)->Bool{
        guard let signals,signals.active,!signals.critical,touchGate.accept(now:now,active:true) else{return false}
        switch kind {
        case .single,.dragEnd:return offer(.wave,priority:2,duration:850,now:now)
        case .double:return offer(.jump,priority:2,duration:850,now:now)
        case .long:return offer(.rest,priority:2,duration:1300,now:now)
        }
    }
    /// Lowest priority finite observed seasonal/brightness event.
    @discardableResult mutating func seasonal(now:Int64,greeting:Bool=false)->Bool{
        guard let signals,signals.active,!signals.critical else{return false}
        return offer(.wave,priority:0,duration:greeting ? 2200:900,now:now)
    }
    @discardableResult private mutating func offer(_ pose:MobilePetPose,priority newPriority:Int,duration:Int64,now:Int64)->Bool{
        guard now>=0,now<=Int64.max-duration else{return false}
        if let deadline,now<deadline,priority>newPriority{return false}
        transient=pose;priority=newPriority;deadline=now+duration;replay &+= 1;return true
    }
    mutating func expire(expectedReplay:Int,now:Int64){
        guard replay==expectedReplay,let deadline,now>=deadline else{return}
        clear()
    }
    private mutating func clear(){
        if transient != nil{replay &+= 1}
        transient=nil;deadline=nil;priority=0
        if signals?.active != true{touchGate.reset()}
    }
}
