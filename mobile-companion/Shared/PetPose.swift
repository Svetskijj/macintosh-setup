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
    case rest, sleep, lowBattery, happy, focus, waiting, exercise, work, idle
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
