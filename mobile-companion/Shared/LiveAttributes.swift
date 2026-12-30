#if os(iOS)
import ActivityKit
import Foundation

struct SessionActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var end: Date?
        var remaining: Int
        var duration: Int
        var paused: Bool
    }
    var sessionID: UUID
    var symbol: String
}
#endif
