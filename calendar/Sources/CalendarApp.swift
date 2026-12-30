import SwiftUI
import Foundation
@main struct MacintoshCalendarApp:App {
    let demo:Bool
    init(){
      if CommandLine.arguments.contains("--self-test"){Self.tests();exit(0)}
      demo=CommandLine.arguments.contains("--demo")
    }
    var body:some Scene {
        WindowGroup{GraphiteCalendarView(demo:demo)}
        #if os(macOS)
        .defaultSize(width:520,height:690)
        #endif
    }
    static func tests(){
        let c=GCalMath.calendar(timeZone:TimeZone(identifier:"Europe/Warsaw")!)
        func date(_ year:Int,_ month:Int,_ day:Int,_ hour:Int=0)->Date{c.date(from:DateComponents(year:year,month:month,day:day,hour:hour))!}
        let feb=GCalMath.grid(date(2028,2,14),using:c);precondition(feb.compactMap{$0}.count==29 && feb.count%7==0)
        precondition(GCalMath.grid(date(2027,2,1),using:c).compactMap{$0}.count==28)
        precondition(GCalMath.shiftedMonth(date(2026,12,31),by:1,using:c)==date(2027,1,1))
        precondition(GCalMath.shiftedMonth(date(2027,1,31),by:-1,using:c)==date(2026,12,1))
        precondition(GCalMath.day(date(2027,3,28),using:c)!.duration==23*3600)
        precondition(GCalMath.day(date(2027,10,31),using:c)!.duration==25*3600)
        let today=GCalMath.day(date(2027,3,28),using:c)!
        precondition(GCalMath.overlaps(start:today.start,end:today.end,window:today))
        precondition(!GCalMath.overlaps(start:today.end,end:today.end,window:today))
        precondition(!GCalMath.overlaps(start:today.start.addingTimeInterval(-3600),end:today.start,window:today))
        let rows=[GCalItem(title:"synthetic A",start:today.start,end:today.end,allDay:true),GCalItem(title:"synthetic B",start:today.end,end:today.end,allDay:false)]
        precondition(GCalAgenda.forDay(today.start,items:rows,calendar:c).map(\.title)==["synthetic A"])
        print("PASS: leap/nonleap month grid, year transition, DST 23/25-hour days, event overlap boundaries and day agenda (synthetic only; no EventKit initialization).")
    }
}
