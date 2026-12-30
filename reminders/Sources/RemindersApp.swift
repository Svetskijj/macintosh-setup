import SwiftUI
import Foundation
@main struct MacintoshRemindersApp:App{
    let demo:Bool
    init(){if CommandLine.arguments.contains("--self-test"){Self.tests();exit(0)};demo=CommandLine.arguments.contains("--demo")}
    var body:some Scene{WindowGroup{GraphiteRemindersView(demo:demo)}
        #if os(macOS)
        .defaultSize(width:500,height:650)
        #endif
    }
    static func tests(){
        precondition(GRemDraftRules.title("  \n ")==nil)
        precondition(GRemDraftRules.title("  synthetic task  ")=="synthetic task")
        precondition(GRemDraftRules.title(String(repeating:"a",count:241))==nil)
        let zone=TimeZone(identifier:"Europe/Warsaw")!;var c=Calendar(identifier:.gregorian);c.timeZone=zone
        let d=c.date(from:DateComponents(year:2027,month:3,day:28,hour:15,minute:12))!
        let due=GRemDraftRules.due(d,zone:zone);precondition(due.calendar?.identifier == .gregorian && due.timeZone==zone && due.date==d)
        print("PASS: pure draft nonempty/length/trim validation and due date Gregorian/timezone/DST conversion; no EventKit initialization.")
    }
}
