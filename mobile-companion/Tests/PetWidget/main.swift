import Foundation
@main struct WidgetTests {
 static func main(){
  var c=Calendar(identifier:.gregorian);c.timeZone=TimeZone(identifier:"Europe/Warsaw")!
  let now=c.date(from:DateComponents(year:2026,month:3,day:28,hour:23,minute:57))!
  let live=ClockWidgetPlan.entries(from:now,systemLive:true,calendar:c)
  precondition(live.dates.count==8 && live.dates[0]==now && live.dates[1]==c.startOfDay(for:c.date(byAdding:.day,value:1,to:now)!))
  let fallback=ClockWidgetPlan.entries(from:now,systemLive:false,calendar:c)
  precondition(fallback.dates.count==17 && fallback.dates.first==now && fallback.dates[1]>now && fallback.reload>fallback.dates.last!)
  precondition(zip(fallback.dates,fallback.dates.dropFirst()).allSatisfy{$0<$1})
  print("PASS widget actual-date calendar rollover and bounded strictly-ordered snapshot fallback (DST test)")
 }
}
