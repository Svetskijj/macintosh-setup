import Foundation

// Platform-independent state machine. No I/O, timers, storage or global input.
enum HMPMode: String, CaseIterable, Identifiable {
    case care, reaction, memory, feed
    var id: String { rawValue }
    var title: String {
        switch self { case .care: "Питомец"; case .reaction: "Реакция"; case .memory: "Память"; case .feed: "Пиксели" }
    }
}
enum HMPMood: String, Equatable { case idle, wave, jump, sad, sleep, runLeft, runRight, waiting, eating }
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
