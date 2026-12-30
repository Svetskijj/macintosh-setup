import Foundation

/// Explicit observed battery state only. Charging/full do not identify
/// USB vs wireless, nor imply the device has entered system StandBy/Nightstand.
enum ChargingClockPower:String,Equatable {
    case unknown,unplugged,charging,full
    var connected:Bool{self == .charging || self == .full}
}
struct ChargingClockGate {
    // At most once per observed power connection. Unknown never rearms.
    private(set) var latched=false
    mutating func shouldOpen(power:ChargingClockPower,enabled:Bool,active:Bool,home:Bool,timerReady:Bool)->Bool{
        if power == .unplugged {latched=false;return false}
        guard power.connected,enabled,active,home,timerReady,!latched else{return false}
        latched=true;return true
    }
    mutating func manuallyOpened(){latched=true}
    mutating func explicitlyEnabled(){latched=false}
    static func shouldAutoClose(power:ChargingClockPower,automatic:Bool)->Bool{
        automatic && power == .unplugged
    }
}
