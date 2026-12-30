import Foundation
func expect(_ value: @autoclosure () -> Bool, _ why: String) {
    guard value() else { fatalError(why) }
}
let t = Date(timeIntervalSince1970: 10000)
expect(Session.Kind.allCases == [.focus, .breakTime], "two timer modes only")
var s = Session()
expect(s.isValid && s.seconds(at: t) == 1500, "initial state")
s.select(.breakTime)
expect(s.seconds(at: t) == 300, "preset")
s.toggle(at: t)
expect(s.seconds(at: t.addingTimeInterval(30)) == 270, "running")
expect(s.seconds(at: t.addingTimeInterval(-1000)) == 300, "clock moved backwards")
s.toggle(at: t.addingTimeInterval(30))
expect(s.phase == .paused && s.seconds(at: t.addingTimeInterval(500)) == 270, "pause")
let data = try JSONEncoder().encode(s)
s = try JSONDecoder().decode(Session.self, from: data)
expect(s.isValid, "persistence")
s.toggle(at: t.addingTimeInterval(500))
expect(s.seconds(at: t.addingTimeInterval(501)) == 269, "resume")
s.reconcile(at: t.addingTimeInterval(800))
expect(s.phase == .finished && s.seconds(at: t) == 0 && s.isValid, "completion")
let identifier = s.id
s.toggle(at: t.addingTimeInterval(800))
expect(s.id != identifier && s.phase == .running, "new session")
s.reset()
expect(s.isValid && s.phase == .ready && s.kind == .breakTime, "reset")
print("PASS: ten core timer assertions")
