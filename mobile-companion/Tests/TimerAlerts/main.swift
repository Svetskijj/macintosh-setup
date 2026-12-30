import Foundation
@MainActor final class FakeAlerts:TimerAlertBackend {
    var auth:TimerAlertAuthorization = .allowed
    var pending:TimerAlertTicket?
    var addCount=0,requestCount=0,cancels=0,clears=0
    var hold=false
    var suspended:CheckedContinuation<Void,Never>?
    func authorization()async->TimerAlertAuthorization{auth}
    func requestAuthorization()async throws->Bool{requestCount+=1;auth = .allowed;return true}
    func cancelPending(){cancels+=1;pending=nil}
    func clearDelivered(){clears+=1}
    func currentTicket()async->TimerAlertTicket?{pending}
    func add(_ ticket:TimerAlertTicket,now:Date)async throws{
      addCount+=1
      if hold {await withCheckedContinuation{c in suspended=c}}
      pending=ticket
    }
    func release(){hold=false;suspended?.resume();suspended=nil}
}
@main struct AlertTest {
    @MainActor static func main()async {
        let t=Date(timeIntervalSince1970:10000)
        var s=Session()
        precondition(TimerAlertPlan.make(session:s,enabled:false,now:t) == .cancel)
        precondition(TimerAlertPlan.make(session:s,enabled:true,now:t) == .cancel)
        s.toggle(at:t)
        guard case .schedule(let ticket)=TimerAlertPlan.make(session:s,enabled:true,now:t) else{fatalError("running")}
        precondition(ticket.sessionID==s.id && ticket.end==t.addingTimeInterval(1500))
        precondition(TimerAlertPlan.make(session:s,enabled:false,now:t) == .cancel)
        precondition(TimerAlertPlan.make(session:s,enabled:true,now:ticket.end) == .preserveCompletion)
        s.toggle(at:t.addingTimeInterval(100))
        precondition(TimerAlertPlan.make(session:s,enabled:true,now:t.addingTimeInterval(100)) == .cancel)
        s.toggle(at:t.addingTimeInterval(200))
        guard case .schedule(let resumed)=TimerAlertPlan.make(session:s,enabled:true,now:t.addingTimeInterval(200)) else{fatalError("resume")}
        precondition(resumed.end==t.addingTimeInterval(1600))
        s.reconcile(at:resumed.end);precondition(TimerAlertPlan.make(session:s,enabled:true,now:resumed.end) == .preserveCompletion)
        s.reset();precondition(TimerAlertPlan.make(session:s,enabled:true,now:t) == .cancel)

        let fake=FakeAlerts(),engine=TimerAlertCoordinator(backend:fake,clock:{t})
        engine.submit(.schedule(ticket));await engine.drain()
        precondition(fake.addCount==1 && fake.pending==ticket && fake.requestCount==0)
        engine.submit(.schedule(ticket));await engine.drain()
        precondition(fake.addCount==1,"same deadline never duplicated")
        engine.submit(.preserveCompletion);await engine.drain()
        precondition(fake.pending==ticket,"natural completion doesn't retract possible delivery")
        engine.submit(.cancel,clearDelivered:true);await engine.drain()
        precondition(fake.pending==nil && fake.clears==1)
        fake.auth = .denied
        engine.submit(.schedule(ticket));await engine.drain()
        precondition(fake.pending==nil && fake.requestCount==0)
        let denied=await engine.requestOnlyAfterUserEnable();precondition(!denied && fake.requestCount==0)
        fake.auth = .notDetermined
        let accepted=await engine.requestOnlyAfterUserEnable();precondition(accepted && fake.requestCount==1)
        engine.submit(.schedule(ticket));await engine.drain()
        precondition(fake.pending==ticket && fake.addCount==2)
        engine.submit(.schedule(resumed));await engine.drain()
        precondition(fake.pending==resumed && fake.addCount==3,"resume replaces earlier timer")
        engine.submit(.cancel);await engine.drain()
        // Pause/reset while a system add is suspended: stale adds cleaned afterwards.
        fake.hold=true;engine.submit(.schedule(ticket))
        for _ in 0..<100 where fake.suspended==nil {await Task.yield()}
        guard fake.suspended != nil else{fatalError("fake add did not suspend")}
        engine.submit(.cancel);fake.release();await engine.drain()
        precondition(fake.pending==nil,"stale add removed")
        // A newer deadline must win even if older async add finishes late.
        fake.hold=true;engine.submit(.schedule(ticket))
        for _ in 0..<100 where fake.suspended==nil {await Task.yield()}
        guard fake.suspended != nil else{fatalError("fake add did not suspend")}
        engine.submit(.schedule(resumed));fake.release();await engine.drain()
        precondition(fake.pending==resumed,"new request wins")
        // No scheduling for expired deadline, even when authorization already granted.
        engine.submit(.cancel);await engine.drain()
        let expired=TimerAlertTicket(sessionID:UUID(),end:t)
        let prior=fake.addCount;engine.submit(.schedule(expired));await engine.drain()
        precondition(fake.addCount==prior && fake.pending==nil)
        print("PASS opt-in, permission denied/no unsolicited request, real timer deadline, pause/resume/reset, no late or duplicate alerts, natural completion, stale add cleanup and newer request wins.")
    }
}
