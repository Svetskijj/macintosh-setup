import Foundation
@main struct AccessoryTest {
  static func main() {
    var c=Calendar(identifier:.gregorian)
    c.timeZone=TimeZone(identifier:"America/New_York")!
    for (month,day) in [(3,7),(10,31)] {
      let now=c.date(from:DateComponents(year:2026,month:month,day:day,hour:23,minute:58))!
      let plan=AccessoryDatePlan.entries(from:now,calendar:c)
      precondition(plan.dates.count==8)
      precondition(plan.dates[0]==now)
      for d in plan.dates.dropFirst(){precondition(c.component(.hour,from:d)==0 && c.component(.minute,from:d)==0)}
      for i in 1..<(plan.dates.count-1) {
        precondition(c.date(byAdding:.day,value:1,to:plan.dates[i])==plan.dates[i+1])
      }
      precondition(plan.reload==c.date(byAdding:.day,value:1,to:plan.dates.last!))
      precondition(plan.dates[1]>now)
    }
    let dates=AccessoryDatePlan.entries(from:Date(timeIntervalSince1970:0),calendar:c,days:50)
    precondition(dates.dates.count==15)
    print("PASS calendar midnight, spring/fall DST, reload, bounded entries")
  }
}