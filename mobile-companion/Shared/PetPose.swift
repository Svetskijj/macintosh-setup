import Foundation

/// Only genuine local application state is used. No external events or audio.
enum MobilePetPose: String, Equatable, Sendable {
    case rest, sleep, lowBattery, happy, focus, waiting
    var atlasKey: String {
        switch self {
        case .rest: return "rest"
        case .sleep: return "sleep"
        case .lowBattery: return "lowBattery"
        case .happy: return "celebrate"
        case .focus: return "running"
        case .waiting: return "waiting"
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
        }
    }
    static func choose(active: Bool, level: Double?, charging: Bool, noNetwork: Bool, session: Session) -> Self {
        guard active else { return .sleep }
        if let level, level.isFinite, (0...1).contains(level), level < 0.15, !charging { return .lowBattery }
        if charging || session.phase == .finished { return .happy }
        if noNetwork { return .waiting }
        if session.phase == .running && session.kind == .focus { return .focus }
        return .rest
    }
}
