import Foundation
@main struct ChargingClockTests {
    static func main() {
        var gate=ChargingClockGate()
        func evaluate(_ power:ChargingClockPower,_ enabled:Bool=true,_ active:Bool=true,_ home:Bool=true,_ timer:Bool=true)->Bool {
            gate.shouldOpen(power:power,enabled:enabled,active:active,home:home,timerReady:timer)
        }
        precondition(!evaluate(.unknown))
        precondition(!evaluate(.unplugged))
        precondition(!evaluate(.charging,false))
        precondition(!evaluate(.charging,true,false))
        precondition(!evaluate(.charging,true,true,false))
        precondition(!evaluate(.charging,true,true,true,false))
        precondition(evaluate(.charging),"first real charging observation only on active idle home")
        precondition(!evaluate(.full),"full is same connection")
        precondition(!evaluate(.unknown) && !evaluate(.charging),"unknown cannot rearm")
        precondition(!evaluate(.unplugged) && evaluate(.full),"observed unplug permits next connection")
        gate.manuallyOpened()
        precondition(!evaluate(.charging),"manual clock and close cannot immediately auto reopen")
        gate.explicitlyEnabled()
        precondition(evaluate(.charging),"explicit user enable rearms")
        precondition(!ChargingClockGate.shouldAutoClose(power:.unknown,automatic:true))
        precondition(!ChargingClockGate.shouldAutoClose(power:.full,automatic:true))
        precondition(!ChargingClockGate.shouldAutoClose(power:.unplugged,automatic:false))
        precondition(ChargingClockGate.shouldAutoClose(power:.unplugged,automatic:true))
        let t=Date(timeIntervalSince1970:1_765_000_056)
        let origin=GraphiteClockMath.tickOrigin(at:t,seconds:false)
        precondition(origin<=t && t.timeIntervalSince(origin)<60 && origin.timeIntervalSince1970.truncatingRemainder(dividingBy:60)==0)
        var c=Calendar(identifier:.gregorian);c.timeZone=TimeZone(secondsFromGMT:0)!
        let midnight=c.date(from:DateComponents(year:2026,month:12,day:31,hour:23,minute:59,second:59))!
        let next=midnight.addingTimeInterval(1)
        precondition(GraphiteClockMath.text(at:midnight,format:.h24,seconds:false,calendar:c,locale:Locale(identifier:"en_US_POSIX"))=="23:59")
        precondition(GraphiteClockMath.text(at:next,format:.h24,seconds:false,calendar:c,locale:Locale(identifier:"en_US_POSIX"))=="00:00")
        precondition(MobileRoute.chargingClock.supported(on:.phone) && MobileRoute.chargingClock.supported(on:.watch))
        precondition(MobileRoute.chargingClock.requiresExplicitTap)
        precondition(MobileRoute.parse(URL(string:"macintoshcompanion://chargingClock")!,expectedScheme:"macintoshcompanion")==nil)
        print("PASS charging-only gate, unknown/off/hidden/timer rejection, once per connection, manual suppression, explicit re-enable, actual unplug auto close, minute boundary/midnight, private in-app route")
    }
}
