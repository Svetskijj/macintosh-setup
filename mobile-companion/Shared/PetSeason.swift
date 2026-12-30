import Foundation

enum PetHemisphere:String,CaseIterable {case north,south}
enum PetWeather:String,CaseIterable {case calendar,snow,rain,sun,clear}
enum PetSeason:String,Equatable {case winter,spring,summer,autumn
    static func at(_ date:Date,hemisphere:PetHemisphere,calendar:Calendar)->Self {
        let m=calendar.component(.month,from:date)
        let month=hemisphere == .north ? m:(m+5)%12+1
        switch month{case 12,1,2:return .winter;case 3...5:return .spring;case 6...8:return .summer;default:return .autumn}
    }
}
struct PetSeasonSnapshot:Equatable {
    let season:PetSeason
    let weather:PetWeather
    let holidayKey:String?
    static func at(_ date:Date,hemisphere:PetHemisphere,weather:PetWeather,enabled:Bool,calendar:Calendar)->Self {
        let season=PetSeason.at(date,hemisphere:hemisphere,calendar:calendar)
        let parts=calendar.dateComponents([.year,.month,.day],from:date)
        let year=parts.year ?? 0
        // Same annual event on Dec 31 and Jan 1; one observed celebration, not a notification.
        let key:String? = !enabled ? nil : (parts.month==12 && parts.day==31 ? "newyear-\(year+1)":parts.month==1 && parts.day==1 ? "newyear-\(year)":nil)
        return .init(season:season,weather:enabled ? weather:.clear,holidayKey:key)
    }
    var snow:Bool {weather == .snow || (weather == .calendar && season == .winter)}
    var rain:Bool{weather == .rain}
    var sun:Bool{weather == .sun || (weather == .calendar && season == .summer)}
    static func calendar(timeZone:TimeZone = .current)->Calendar {var c=Calendar(identifier:.gregorian);c.timeZone=timeZone;return c}
}
struct PetBrightnessGate {
    private var last:Double?
    private var fired:Int64?
    mutating func reset(){last=nil}
    mutating func observe(_ value:Double,active:Bool,critical:Bool,now:Int64)->Bool {
        guard active,value.isFinite,(0...1).contains(value),now>=0 else{reset();return false}
        defer{last=value}
        guard !critical,let previous=last,abs(value-previous)>=0.18 else{return false}
        if let fired {guard now>=fired,now-fired>=15_000 else{return false}}
        fired=now;return true
    }
}
