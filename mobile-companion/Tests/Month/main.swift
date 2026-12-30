import Foundation
@main struct MonthTests {
 static func main() {
  var c=Calendar(identifier:.gregorian); c.timeZone=TimeZone(identifier:"America/New_York")!; c.firstWeekday=2
  for (year,month,count,offset) in [(2024,2,29,3),(2026,2,28,6),(2026,3,31,6),(2026,12,31,1)] {
   let date=c.date(from:DateComponents(year:year,month:month,day:15))!
   let g=MonthGrid(date:date,calendar:c)
   precondition(g.days.count==42 && g.weekdays.count==7)
   let dates=g.days.compactMap{$0};precondition(dates.count==count)
   precondition(g.days.firstIndex(where:{$0 != nil})==offset)
   precondition(dates.map{c.component(.day,from:$0)}==Array(1...count))
   precondition(dates.filter{c.isDate($0,inSameDayAs:date)}.count==1)
  }
  c.firstWeekday=1
  let d=c.date(from:DateComponents(year:2026,month:2,day:1))!
  precondition(MonthGrid(date:d,calendar:c).days[0] != nil)
  print("PASS leap, leading offset, Sunday/Monday start, month boundaries, unique today")
 }
}
