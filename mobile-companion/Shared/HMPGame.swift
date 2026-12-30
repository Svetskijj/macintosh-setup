import Foundation

// Platform-independent state machine. No I/O, timers, storage or global input.
enum HMPMode: String, CaseIterable, Identifiable {
    case care, reaction, memory, feed
    var id: String { rawValue }
    var title: String {
        switch self { case .care: "Питомец"; case .reaction: "Реакция"; case .memory: "Память"; case .feed: "Пиксели" }
    }
}
enum HMPMood: String, Equatable { case idle, wave, jump, sad, sleep, runLeft, runRight, waiting, eating, rest, work, stretch, focus }
enum HMPPhase: Equatable { case idle, reactionWaiting, reactionReady, memoryShow, memoryInput, feed, finished }
enum HMPSymbol: Int, CaseIterable, Identifiable { 
    case circle, square, triangle
    var id: Int { rawValue }
    var label: String { switch self { case .circle: "Круг"; case .square: "Квадрат"; case .triangle: "Треугольник" } }
    var glyph: String { switch self { case .circle: "●"; case .square: "■"; case .triangle: "▲" } }
}
enum HMPResult: Equatable {
    case tooEarly, reaction(milliseconds:Int), memory(level:Int), pixels(hits:Int, attempts:Int, milliseconds:Int)
}
struct HMPRandom {
    private var state: UInt64
    init(seed:UInt64) { state = seed }
    mutating func next(_ upper:Int)->Int {
        precondition(upper>0)
        state &+= 0x9E3779B97F4A7C15
        var z=state
        z=(z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z=(z ^ (z >> 27)) &* 0x94D049BB133111EB
        z ^= z >> 31
        return Int(z % UInt64(upper))
    }
}
struct HMPGame {
    private(set) var mode: HMPMode = .care
    private(set) var phase: HMPPhase = .idle
    private(set) var mood: HMPMood = .idle
    private(set) var result: HMPResult?
    private(set) var reactionDue: Int64 = 0
    private(set) var readyAt: Int64 = 0
    private(set) var sequence: [HMPSymbol] = []
    private(set) var entered = 0
    private(set) var memoryLevel = 0
    private(set) var target: Int = 0
    private(set) var hits = 0
    private(set) var attempts = 0
    private(set) var feedStarted: Int64 = 0
    private var rng: HMPRandom
    static let feedRounds = 10
    init(seed:UInt64) { rng=HMPRandom(seed:seed) }

    mutating func select(_ newMode:HMPMode) {
        mode = newMode; reset()
    }
    mutating func reset() {
        phase = .idle; mood = .idle; result=nil;reactionDue=0;readyAt=0
        sequence=[];entered=0;memoryLevel=0;target=0;hits=0;attempts=0;feedStarted=0
    }
    mutating func setCareMood(_ newMood:HMPMood) {
        guard mode == .care else { return };mood=newMood
    }
    mutating func begin(now:Int64) {
        reset()
        switch mode {
        case .care: return
        case .reaction:
            phase = .reactionWaiting; mood = .waiting
            reactionDue = now + Int64(1200+rng.next(2001))
        case .memory:
            phase = .memoryShow; mood = .waiting
            makeMemory(length:3)
        case .feed:
            phase = .feed; mood = .waiting
            target=rng.next(3);feedStarted=now
        }
    }
    // Called only when the UI actually presents the ready cue. A late Task
    // must not punish the player for a cue that wasn't visible yet.
    mutating func showReady(now:Int64) {
        guard phase == .reactionWaiting, now >= reactionDue else { return }
        readyAt=now;phase = .reactionReady;mood = .jump
    }
    mutating func reactionTap(now:Int64) {
        guard mode == .reaction else { return }
        switch phase {
        case .reactionWaiting: result = .tooEarly;mood = .sad;phase = .finished
        case .reactionReady:
            result = .reaction(milliseconds:Int(max(0,now-readyAt)));mood = .jump;phase = .finished
        default: break
        }
    }
    private mutating func makeMemory(length:Int) {
        sequence=(0..<length).map { _ in HMPSymbol.allCases[rng.next(HMPSymbol.allCases.count)] }
        entered=0
    }
    mutating func hideMemory() {
        guard mode == .memory,phase == .memoryShow else { return }
        phase = .memoryInput;mood = .idle
    }
    mutating func memoryTap(_ symbol:HMPSymbol) {
        guard phase == .memoryInput, entered < sequence.count else { return }
        if sequence[entered] != symbol { result = .memory(level:memoryLevel);mood = .sad;phase = .finished;return }
        entered += 1
        if entered == sequence.count {
            memoryLevel += 1; mood = .jump
            if sequence.count >= 6 { result = .memory(level:memoryLevel);phase = .finished }
            else {makeMemory(length:sequence.count+1);phase = .memoryShow}
        }
    }
    mutating func feedTap(_ slot:Int,now:Int64) {
        guard phase == .feed,(0..<3).contains(slot) else { return }
        attempts += 1
        if slot==target { hits+=1;mood = .eating } else { mood = .sad }
        if attempts>=Self.feedRounds {
            result = .pixels(hits:hits,attempts:attempts,milliseconds:Int(max(0,now-feedStarted)))
            mood=hits>=7 ? .jump : .wave;phase = .finished;return
        }
        // A fresh target is always on a different button after each attempt.
        target=(target+1+rng.next(2))%3
    }
}


// MARK: - Virtual care activities and optional local scenario destinations
enum HMPCareAction:String,CaseIterable,Identifiable {
    case feed, stretch, play, work, rest, sleep, greet, wake, runLeft, runRight
    var id:String{rawValue}
    var title:String {
        switch self{case .feed:"Покормить";case .stretch:"Разминка";case .play:"Играть";case .work:"Работать";case .rest:"Отдых";case .sleep:"Спать";case .greet:"Привет";case .wake:"Будить";case .runLeft:"Бежать влево";case .runRight:"Бежать вправо"}
    }
    var symbol:String {
        switch self{case .feed:"diamond.fill";case .stretch:"figure.flexibility";case .play:"gamecontroller";case .work:"laptopcomputer";case .rest:"cup.and.saucer";case .sleep:"moon.zzz";case .greet:"hand.wave";case .wake:"sun.max";case .runLeft:"arrow.left";case .runRight:"arrow.right"}
    }
}
enum HMPCarePreset:String,CaseIterable,Identifiable {
    case morning, work, focus, breakTime, sport, rest, evening
    var id:String{rawValue}
    var title:String {
        switch self{case .morning:"Утро";case .work:"Работа";case .focus:"Фокус";case .breakTime:"Перерыв";case .sport:"Спорт";case .rest:"Отдых";case .evening:"Вечер"}
    }
    var symbol:String {
        switch self{case .morning:"sunrise";case .work:"laptopcomputer";case .focus:"scope";case .breakTime:"cup.and.saucer";case .sport:"figure.run";case .rest:"pause.circle";case .evening:"moon.stars"}
    }
    /// Optional navigation offered as a separate user action, never invoked by
    /// selecting a preset. No real timer is started or changed here.
    var destination:MobileRoute? {
        switch self{case .work:return .toolbox;case .focus,.breakTime:return .timer;default:return nil}
    }
}
struct HMPCareStep:Equatable {
    let mood:HMPMood
    let milliseconds:Int64
}
struct HMPCarePlan:Equatable {
    let title:String
    let steps:[HMPCareStep]
    let finalMood:HMPMood
    let finalText:String
    static func step(_ mood:HMPMood,_ ms:Int64)->HMPCareStep{.init(mood:mood,milliseconds:ms)}
    static func action(_ action:HMPCareAction)->Self {
        switch action {
        case .feed:return .init(title:"Угощение пикселем",steps:[step(.eating,900),step(.jump,850)],finalMood:.idle,finalText:"Пиксель получен")
        case .stretch:return .init(title:"Разминка питомца",steps:[step(.stretch,850),step(.rest,1100)],finalMood:.idle,finalText:"Разминка завершена")
        case .play:return .init(title:"Играет",steps:[step(.jump,850),step(.wave,700)],finalMood:.idle,finalText:"Можно снова играть")
        case .work:return .init(title:"Работа питомца",steps:[step(.focus,950)],finalMood:.work,finalText:"Локальный рабочий режим")
        case .rest:return .init(title:"Отдых питомца",steps:[],finalMood:.rest,finalText:"Отдыхает")
        case .sleep:return .init(title:"Сон питомца",steps:[step(.rest,1300)],finalMood:.sleep,finalText:"Спит. Коснись, чтобы разбудить.")
        case .greet,.wake:return .init(title:action == .wake ? "Просыпается":"Привет!",steps:[step(.wave,700)],finalMood:.idle,finalText:"Бодрствует")
        case .runLeft,.runRight:return .init(title:action.title,steps:[step(action == .runLeft ? .runLeft:.runRight,850)],finalMood:.idle,finalText:"Бодрствует")
        }
    }
    static func preset(_ preset:HMPCarePreset)->Self {
        switch preset{
        case .morning:return .init(title:"Утро · приветствие",steps:[step(.wave,700),step(.stretch,850)],finalMood:.idle,finalText:"Утренний режим питомца")
        case .work:return .init(title:"Работа",steps:[step(.focus,1000)],finalMood:.work,finalText:"Рабочий режим питомца")
        case .focus:return .init(title:"Фокус",steps:[step(.focus,1200)],finalMood:.work,finalText:"Режим фокуса питомца. Таймер отдельно.")
        case .breakTime:return .init(title:"Перерыв",steps:[step(.wave,700)],finalMood:.rest,finalText:"Перерыв питомца")
        case .sport:return .init(title:"Спорт · питомец бежит",steps:[step(.runRight,1100),step(.runLeft,1100),step(.jump,850)],finalMood:.rest,finalText:"Разминка питомца завершена")
        case .rest:return .init(title:"Отдых",steps:[],finalMood:.rest,finalText:"Отдыхает")
        case .evening:return .init(title:"Вечер",steps:[step(.rest,1800)],finalMood:.sleep,finalText:"Спит. Коснись, чтобы разбудить.")
        }
    }
}
/// Monotonic, finite sequence state; no background loop, hunger metric, health
/// inference or external event. A stale completion cannot change a newer mood.
struct HMPCareState {
    private(set) var mood:HMPMood = .idle
    private(set) var text="Погладь, перетащи или выбери действие."
    private(set) var token:Int=0
    private(set) var replay:Int=0
    private(set) var fedPixels:Int=0
    private(set) var preset:HMPCarePreset?
    private var plan:HMPCarePlan?
    private var started:Int64=0
    private var activeStep:Int?
    var asleep:Bool{mood == .sleep}
    var pending:Bool{plan != nil}
    mutating func begin(_ action:HMPCareAction,now:Int64)->Int {
        preset=nil
        if action == .feed {fedPixels=min(999,fedPixels+1)}
        return beginPlan(.action(action),now:now)
    }
    mutating func choose(_ preset:HMPCarePreset,now:Int64)->Int {
        self.preset=preset
        return beginPlan(.preset(preset),now:now)
    }
    private mutating func beginPlan(_ next:HMPCarePlan,now:Int64)->Int {
        token &+= 1; replay &+= 1;plan=next;started=now;activeStep=nil;text=next.title
        _=advance(token:token,now:now)
        return token
    }
    // Returns the next positive delay until another discrete step; nil means
    // finished/sustained pose. Delayed callbacks skip expired steps.
    @discardableResult mutating func advance(token expected:Int,now:Int64)->Int64? {
        guard token==expected,let plan else{return nil}
        let elapsed=max(0,now-started)
        var cumulative:Int64=0
        for(i,step) in plan.steps.enumerated() {
            cumulative += step.milliseconds
            if elapsed<cumulative {
                if activeStep != i {activeStep=i;mood=step.mood;replay &+= 1}
                return max(1,cumulative-elapsed)
            }
        }
        mood=plan.finalMood;text=plan.finalText;activeStep=nil;self.plan=nil;replay &+= 1
        return nil
    }
    mutating func cancel(toIdle:Bool=true) {
        token &+= 1;plan=nil;activeStep=nil;preset=nil;replay &+= 1
        if toIdle{mood = .idle;text="Погладь, перетащи или выбери действие."}
    }
}


// MARK: - User-created scenario steps. No scripts, arbitrary URLs, or external operations.
enum HMPScenarioStepKind:String,Codable,CaseIterable {case petAction, petPreset, timerPreset, module}
enum HMPSafeScenarioModule:String,CaseIterable,Codable {
    case clock, toolbox, calendar, reminders, settings
    var route:MobileRoute {switch self{case .clock:.clock;case .toolbox:.toolbox;case .calendar:.calendar;case .reminders:.reminders;case .settings:.settings}}
    var title:String{switch self{case .clock:"Часы";case .toolbox:"Инструменты";case .calendar:"Календарь";case .reminders:"Напоминания";case .settings:"Настройки"}}
}
struct HMPScenarioStep:Codable,Equatable,Hashable,Identifiable {
    let kind:HMPScenarioStepKind
    let value:String
    var id:String{kind.rawValue+":"+value}
    var isTerminal:Bool{kind == .timerPreset || kind == .module}
    var action:HMPCareAction?{kind == .petAction ? HMPCareAction(rawValue:value):nil}
    var preset:HMPCarePreset?{kind == .petPreset ? HMPCarePreset(rawValue:value):nil}
    var timer:Session.Kind?{kind == .timerPreset ? Session.Kind(rawValue:value):nil}
    var module:HMPSafeScenarioModule?{kind == .module ? HMPSafeScenarioModule(rawValue:value):nil}
    var valid:Bool{action != nil || preset != nil || timer != nil || module != nil}
    var title:String{
        if let action{return "Питомец: "+action.title}
        if let preset{return "Сценарий: "+preset.title}
        if let timer{return "Таймер: "+timer.label}
        if let module{return "Открыть: "+module.title}
        return "Неизвестный шаг"
    }
    static let choices:[Self]=HMPCareAction.allCases.map{.init(kind:.petAction,value:$0.rawValue)}
      + HMPCarePreset.allCases.map{.init(kind:.petPreset,value:$0.rawValue)}
      + Session.Kind.allCases.map{.init(kind:.timerPreset,value:$0.rawValue)}
      + HMPSafeScenarioModule.allCases.map{.init(kind:.module,value:$0.rawValue)}
}
struct HMPUserScenario:Codable,Equatable,Identifiable {
    var id=UUID()
    var name:String
    var steps:[HMPScenarioStep]
    static let maxSteps=6
    static let maxNameCharacters=40
    var cleanName:String{name.trimmingCharacters(in:.whitespacesAndNewlines)}
    var valid:Bool {
        !cleanName.isEmpty && cleanName.count<=Self.maxNameCharacters &&
        cleanName.utf8.count<=160 && name.rangeOfCharacter(from:.controlCharacters)==nil &&
        (1...Self.maxSteps).contains(steps.count) && steps.allSatisfy{ $0.valid } &&
        steps.dropLast().allSatisfy{!$0.isTerminal}
    }
    static func copy(of preset:HMPCarePreset)->Self{
        var result=[HMPScenarioStep(kind:.petPreset,value:preset.rawValue)]
        // A built-in copied preset may include one optional explicit terminal step.
        switch preset{
        case .work:result.append(.init(kind:.module,value:HMPSafeScenarioModule.toolbox.rawValue))
        case .focus:result.append(.init(kind:.timerPreset,value:Session.Kind.focus.rawValue))
        case .breakTime:result.append(.init(kind:.timerPreset,value:Session.Kind.breakTime.rawValue))
        default:break
        }
        return .init(name:preset.title+" — копия",steps:result)
    }
}
struct HMPScenarioStore:Codable,Equatable {
    let schemaVersion:Int
    private(set) var scenarios:[HMPUserScenario]
    static let maxScenarios=20
    static let maxBytes=65_536
    static let empty=Self(schemaVersion:1,scenarios:[])
    enum Problem:Error{case invalid,tooLarge,limit}
    var valid:Bool {
        schemaVersion==1 && scenarios.count<=Self.maxScenarios &&
        Set(scenarios.map{ $0.id }).count==scenarios.count && scenarios.allSatisfy{$0.valid}
    }
    static func decode(_ data:Data)throws->Self{
        if data.isEmpty{return .empty}
        guard data.count<=maxBytes else{throw Problem.tooLarge}
        let result=try JSONDecoder().decode(Self.self,from:data)
        guard result.valid else{throw Problem.invalid}
        return result
    }
    func encode()throws->Data{
        guard valid else{throw Problem.invalid}
        let data=try JSONEncoder().encode(self);guard data.count<=Self.maxBytes else{throw Problem.tooLarge}
        return data
    }
    mutating func save(_ scenario:HMPUserScenario)throws{
        var normalized=scenario;normalized.name=scenario.cleanName
        guard normalized.valid else{throw Problem.invalid}
        if let i=scenarios.firstIndex(where:{$0.id==normalized.id}){scenarios[i]=normalized}
        else {guard scenarios.count<Self.maxScenarios else{throw Problem.limit};scenarios.append(normalized)}
    }
    mutating func delete(id:UUID){scenarios.removeAll{$0.id==id}}
    mutating func move(id:UUID,delta:Int){
        guard delta == -1 || delta == 1,let i=scenarios.firstIndex(where:{$0.id==id}),
              scenarios.indices.contains(i+delta) else{return}
        scenarios.swapAt(i,i+delta)
    }
}
/// Step-by-step runner: selecting or starting a scenario does not execute any
/// step; only the distinct "Выполнить шаг" button consumes it. Terminal
/// navigation/preset is last, so dismissing the playground cannot lose hidden steps.
struct HMPScenarioRunner{
    private(set) var scenario:HMPUserScenario?
    private(set) var index=0
    var next:HMPScenarioStep?{guard let scenario,scenario.steps.indices.contains(index) else{return nil};return scenario.steps[index]}
    var complete:Bool{scenario != nil && next==nil}
    mutating func start(_ item:HMPUserScenario)->Bool{
        guard item.valid else{return false}
        scenario=item;index=0;return true
    }
    mutating func executeNext()->HMPScenarioStep?{
        guard let step=next,step.valid else{return nil}
        index+=1;return step
    }
    mutating func cancel(){scenario=nil;index=0}
}

// Existing active/paused timer must never be replaced by a scenario.
enum HMPScenarioTimerPolicy {
    static func canSelect(_ phase:Session.Phase)->Bool{phase == .ready || phase == .finished}
}


// Gesture-only virtual care. Critical game timing bypasses this mapping.
enum PetCareGesturePolicy {
    static func action(_ gesture:PetLocalGesture,asleep:Bool,direction:Int?=nil)->HMPCareAction{
        if asleep{return .wake}
        switch gesture{
        case .single:return .greet
        case .double:return .play
        case .long:return .sleep
        case .dragEnd:
            guard let direction else{return .greet}
            if (2...6).contains(direction){return .runRight}
            if (10...14).contains(direction){return .runLeft}
            return .greet
        }
    }
}
