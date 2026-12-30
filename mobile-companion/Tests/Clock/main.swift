import Foundation
@main struct ClockTests {
    static func main(){
        var cal=Calendar(identifier:.gregorian)
        cal.timeZone=TimeZone(secondsFromGMT:0)!
        let us=Locale(identifier:"en_US"),ru=Locale(identifier:"ru_RU")
        func d(_ h:Int,_ minute:Int=5,_ second:Int=7)->Date{
            cal.date(from:DateComponents(year:2026,month:12,day:30,hour:h,minute:minute,second:second))!
        }
        precondition(GraphiteClockMath.text(at:d(0),format:.h24,seconds:true,calendar:cal,locale:ru)=="00:05:07")
        precondition(GraphiteClockMath.text(at:d(23),format:.h24,seconds:false,calendar:cal,locale:us)=="23:05")
        precondition(GraphiteClockMath.text(at:d(0),format:.h12,seconds:false,calendar:cal,locale:us).hasPrefix("12:05 AM"))
        precondition(GraphiteClockMath.text(at:d(12),format:.h12,seconds:true,calendar:cal,locale:us).hasPrefix("12:05:07 PM"))
        precondition(GraphiteClockMath.text(at:d(23),format:.h12,seconds:false,calendar:cal,locale:us).hasPrefix("11:05 PM"))
        let autoUS=GraphiteClockMath.text(at:d(15),format:.system,seconds:false,calendar:cal,locale:us)
        let autoRU=GraphiteClockMath.text(at:d(15),format:.system,seconds:false,calendar:cal,locale:ru)
        precondition(autoUS != autoRU, "locale-specific system representation")
        let withSeconds=GraphiteClockMath.text(at:d(15),format:.system,seconds:true,calendar:cal,locale:ru)
        precondition(withSeconds.contains("07"),"seconds included")
        var warsaw=cal;warsaw.timeZone=TimeZone(identifier:"Europe/Warsaw")!
        let spring=cal.date(from:DateComponents(year:2026,month:3,day:29,hour:0,minute:59,second:59))!
        let after=spring.addingTimeInterval(1)
        precondition(GraphiteClockMath.text(at:spring,format:.h24,seconds:true,calendar:warsaw,locale:ru)=="01:59:59")
        precondition(GraphiteClockMath.text(at:after,format:.h24,seconds:true,calendar:warsaw,locale:ru)=="03:00:00")
        precondition(GraphiteClockMath.tickOrigin(at:d(15),seconds:false)==d(15,5,0))
        precondition(GraphiteClockMath.tickOrigin(at:d(15).addingTimeInterval(0.9),seconds:true)==d(15))
        let live=ClockWidgetPlan.entries(from:d(15),systemLive:true,calendar:cal)
        let old=ClockWidgetPlan.entries(from:d(15),systemLive:false,calendar:cal)
        precondition(live.dates.count==8 && live.dates[0]==d(15))
        precondition(old.dates.count==17 && old.dates[0]==d(15) && old.dates[1]==d(15,15,0))
        precondition(old.reload>old.dates.last!)
        print("PASS 24h/12h midnight/noon, locale, seconds, timezone/DST, aligned boundaries, native-live vs labelled snapshot plans.")
    }
}
