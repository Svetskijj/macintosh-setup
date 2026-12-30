import Foundation

struct Session: Codable, Hashable, Sendable {
    enum Phase: String, Codable, Hashable, Sendable { case ready, running, paused, finished }
    enum Kind: String, Codable, Hashable, CaseIterable, Sendable {
        case focus, breakTime
        var symbol: String {
            switch self { case .focus: return "scope"; case .breakTime: return "cup.and.saucer" }
        }
        var label: String {
            switch self { case .focus: return "Фокус"; case .breakTime: return "Перерыв" }
        }
        var seconds: Int {
            switch self { case .focus: return 25*60; case .breakTime: return 5*60 }
        }
    }

    private(set) var id = UUID()
    private(set) var kind: Kind = .focus
    private(set) var phase: Phase = .ready
    private(set) var duration: Int = 25*60
    private(set) var remaining: Int = 25*60
    private(set) var end: Date?

    func seconds(at now: Date) -> Int {
        guard phase == .running, let end else { return remaining }
        return max(0, min(duration, Int(ceil(min(Double(duration), max(0, end.timeIntervalSince(now)))))))
    }
    func eligibleForLiveActivity(at now: Date) -> Bool {
        (phase == .running || phase == .paused) && seconds(at: now) > 0
    }
    mutating func reconcile(at now: Date) {
        if phase == .running && seconds(at: now) == 0 { phase = .finished; remaining = 0; end = nil }
    }
    mutating func select(_ kind: Kind) {
        self = Session()
        self.kind = kind
        duration = kind.seconds
        remaining = duration
    }
    mutating func toggle(at now: Date) {
        reconcile(at: now)
        switch phase {
        case .running: remaining = seconds(at: now); end = nil; phase = .paused
        case .ready, .paused: end = now.addingTimeInterval(Double(remaining)); phase = .running
        case .finished: let selected = kind; select(selected); end = now.addingTimeInterval(Double(remaining)); phase = .running
        }
    }
    mutating func reset() { select(kind) }
    var isValid: Bool {
        duration == kind.seconds && (0...duration).contains(remaining) &&
        (phase == .running ? end != nil && remaining > 0 : end == nil) &&
        (phase == .finished ? remaining == 0 : remaining > 0)
    }
}


// Strict local routes. No external URL, network call, imported data or automatic transfer.
enum MobilePlatform {case phone, watch}
enum MobileRoute:String,CaseIterable,Identifiable,Sendable {
    case timer, toolbox, calendar, pet, clock, camera, video, photos, notes, settings, reminders, bro, keyboard, health, care, chargingClock
    var id:String{rawValue}
    // Health and Care are intentionally in-app tap destinations only in this QA candidate.
    var requiresExplicitTap:Bool{self == .health || self == .care || self == .chargingClock}
    func supported(on platform:MobilePlatform)->Bool {
        switch platform {
        case .phone:return true
        case .watch:
            switch self{
            case .timer,.toolbox,.calendar,.pet,.clock,.settings,.reminders,.bro,.notes,.health,.care,.chargingClock:return true
            case .camera,.video,.photos,.keyboard:return false
            }
        }
    }
    static func parse(_ url:URL, expectedScheme:String)->Self? {
        guard let c=URLComponents(url:url,resolvingAgainstBaseURL:false),
              c.scheme?.lowercased()==expectedScheme.lowercased(),
              c.user==nil,c.password==nil,c.port==nil,c.query==nil,c.fragment==nil,
              c.path.isEmpty || c.path=="/",
              let host=c.host?.lowercased(),let route=Self(rawValue:host),!route.requiresExplicitTap else{return nil}
        switch expectedScheme.lowercased(){
        case "macintoshcompanion":return route.supported(on:.phone) ? route:nil
        case "macintoshwatch":return route.supported(on:.watch) ? route:nil
        default:return nil
        }
    }
}


// Local timer alerts are derived only from actual session state. Not a clock alarm,
// health notification or push. No scheduling at or after the real deadline.
struct TimerAlertTicket:Equatable,Hashable,Sendable {
    let sessionID:UUID
    let end:Date
}
enum TimerAlertPlan:Equatable,Sendable {
    case cancel
    case preserveCompletion
    case schedule(TimerAlertTicket)
    static func make(session:Session,enabled:Bool,now:Date)->Self {
        guard enabled,session.isValid else{return .cancel}
        if session.phase == .running {
            guard let end=session.end,session.seconds(at:now)>0,end>now else{return .preserveCompletion}
            return .schedule(TimerAlertTicket(sessionID:session.id,end:end))
        }
        // A genuine natural completion must not retract a pending/delivering
        // system notification right at zero. Explicit reset/pause/disable cancels.
        if session.phase == .finished{return .preserveCompletion}
        return .cancel
    }
}

// Local app gesture semantics shared by pet and game reducers.
enum PetLocalGesture:Equatable{case single,double,long,dragEnd}
