import Foundation
@main struct SeasonalTests {
 static func main() {
  var c=PetSeasonSnapshot.calendar(timeZone:TimeZone(secondsFromGMT:0)!)
  func d(_ year:Int,_ month:Int,_ day:Int)->Date{c.date(from:DateComponents(year:year,month:month,day:day,hour:12))!}
  for m in 1...12 {let a=PetSeason.at(d(2026,m,15),hemisphere:.north,calendar:c);let b=PetSeason.at(d(2026,(m+5)%12+1,15),hemisphere:.south,calendar:c);precondition(a==b)}
  let end=PetSeasonSnapshot.at(d(2026,12,31),hemisphere:.north,weather:.calendar,enabled:true,calendar:c)
  let start=PetSeasonSnapshot.at(d(2027,1,1),hemisphere:.north,weather:.calendar,enabled:true,calendar:c)
  precondition(end.holidayKey==start.holidayKey && end.snow && !end.sun)
  precondition(PetSeasonSnapshot.at(d(2026,7,1),hemisphere:.north,weather:.rain,enabled:true,calendar:c).rain)
  precondition(!PetSeasonSnapshot.at(d(2026,12,31),hemisphere:.north,weather:.snow,enabled:false,calendar:c).snow)
  c.timeZone=TimeZone(identifier:"Pacific/Auckland")!;precondition(PetSeasonSnapshot.at(d(2027,1,1),hemisphere:.south,weather:.calendar,enabled:true,calendar:c).sun)
  var gate=PetBrightnessGate();precondition(!gate.observe(0.1,active:true,critical:false,now:0));precondition(!gate.observe(0.2,active:true,critical:false,now:100));precondition(gate.observe(0.5,active:true,critical:false,now:200));precondition(!gate.observe(0.9,active:true,critical:false,now:300));precondition(!gate.observe(0.4,active:true,critical:true,now:15300));precondition(gate.observe(0.8,active:true,critical:false,now:15400));precondition(!gate.observe(.nan,active:true,critical:false,now:15500));precondition(!gate.observe(0.2,active:true,critical:false,now:15600));precondition(!gate.observe(0.7,active:false,critical:false,now:35000))
  print("PASS seasons by hemisphere/local calendar, manual weather, annual one-shot key, disabled style, brightness edge/cooldown/critical rejection")
 }
}
