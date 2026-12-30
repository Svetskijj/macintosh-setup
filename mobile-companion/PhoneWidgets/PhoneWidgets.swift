import SwiftUI
import WidgetKit
import ActivityKit

private let launchURL = URL(string: "macintoshcompanion://timer")!
private let toolsURL = URL(string: "macintoshcompanion://toolbox")!
private let calendarURL = URL(string:"macintoshcompanion://calendar")!
private let petURL = URL(string:"macintoshcompanion://pet")!
private let clockURL = URL(string:"macintoshcompanion://clock")!

struct Countdown: View {
    let state: SessionActivity.ContentState
    var body: some View {
        Group {
            if let end = state.end {
                Text(timerInterval: min(Date(), end)...end, countsDown: true, showsHours: false)
            } else {
                Text(String(format: "%02d:%02d", state.remaining / 60, state.remaining % 60))
            }
        }
        .font(.system(.body, design: .monospaced).weight(.semibold))
        .monospacedDigit()
    }
}

/// WidgetKit's native time-driven progress: no updates fabricated by the widget.
struct LiveTimerProgress: View {
    let state: SessionActivity.ContentState
    var body: some View {
        Group {
            if let end = state.end {
                let start = end.addingTimeInterval(-Double(max(1, state.duration)))
                ProgressView(timerInterval: start...end, countsDown: true)
                    .progressViewStyle(.linear)
            } else {
                ProgressView(value: Double(max(0, min(state.remaining, state.duration))), total: Double(max(1, state.duration)))
                    .progressViewStyle(.linear)
            }
        }
        .tint(.white)
        .labelsHidden()
        .accessibilityLabel("Остаток времени")
    }
}

struct MacintoshLive: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: SessionActivity.self) { context in
            VStack(spacing: 6) {
                HStack {
                    StaticWidgetPet().frame(width:30,height:32)
                    Image(systemName: context.attributes.symbol).font(.caption) 
                    Spacer()
                    Countdown(state: context.state)
                    Image(systemName: context.state.paused ? "pause.fill" : "timer")
                }
                LiveTimerProgress(state: context.state)
            }
            .padding(18)
            .activityBackgroundTint(.black)
            .activitySystemActionForegroundColor(.white)
            .widgetURL(launchURL)
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    StaticWidgetPet().frame(width:34,height:36)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Countdown(state: context.state)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 3) {
                        LiveTimerProgress(state: context.state)
                        Link(destination: launchURL) {
                            Image(systemName: "arrow.up.right.square")
                                .frame(maxWidth: .infinity, minHeight: 28)
                                .accessibilityLabel("Открыть управление таймером")
                        }
                    }
                }
            } compactLeading: {
                StaticWidgetPet().frame(width:18,height:20)
            } compactTrailing: {
                Countdown(state: context.state)
                    .font(.system(.caption2, design: .monospaced))
                    .frame(maxWidth: 48)
                    .minimumScaleFactor(0.75)
            } minimal: {
                Image(systemName: context.state.paused ? "pause.fill" : "timer")
            }
            .widgetURL(launchURL)
            .keylineTint(.gray)
        }
    }
}

// Calendar and clock snapshots are real system dates, not a continuous clock.
// WidgetKit chooses scheduling; label the snapshot time rather than promise per-minute refresh.
struct LauncherEntry: TimelineEntry { let date: Date }
struct LauncherProvider: TimelineProvider {
    func placeholder(in context: Context) -> LauncherEntry { LauncherEntry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (LauncherEntry) -> Void) { completion(placeholder(in: context)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<LauncherEntry>) -> Void) {
        let now=Date()
        if [.accessoryCircular,.accessoryRectangular,.accessoryInline].contains(context.family) {
            let plan=AccessoryDatePlan.entries(from:now)
            completion(Timeline(entries:plan.dates.map{LauncherEntry(date:$0)},policy:.after(plan.reload)))
            return
        }
        let cal=Calendar.autoupdatingCurrent
        let minute=cal.dateInterval(of:.minute,for:now)?.start ?? now
        let next=cal.date(byAdding:.minute,value:15-(cal.component(.minute,from:minute)%15),to:minute) ?? now.addingTimeInterval(900)
        let dates=[now]+(0..<16).compactMap{cal.date(byAdding:.minute,value:15*$0,to:next)}
        completion(Timeline(entries:dates.map{LauncherEntry(date:$0)},policy:.after(next.addingTimeInterval(16*900))))
    }
}
struct RetroDatePanel:View {
    let date:Date
    let calendar:Bool
    let compact:Bool
    var body:some View {
        VStack(alignment:.leading,spacing:4) {
            HStack(spacing:4) {
                Image(systemName:"calendar")
                Text(date,format:.dateTime.weekday(.abbreviated).month(.abbreviated)).lineLimit(1)
            }.font(.system(.caption2,design:.monospaced)).foregroundStyle(.secondary)
            Text(date,format:.dateTime.day()).font(.system(size:compact ? 27:36,weight:.bold,design:.monospaced)).monospacedDigit()
            if calendar {
                let cal=Calendar.autoupdatingCurrent
                let base=cal.dateInterval(of:.weekOfYear,for:date)?.start ?? cal.startOfDay(for:date)
                HStack(spacing:3) {
                    ForEach(0..<7,id:\.self) { i in
                        if let day=cal.date(byAdding:.day,value:i,to:base) {
                            let today=cal.isDate(day,inSameDayAs:date)
                            Text(day,format:.dateTime.day()).font(.system(size:9,weight:today ? .bold:.regular,design:.monospaced))
                                .frame(maxWidth:.infinity,minHeight:15)
                                .foregroundStyle(today ? .black:.white)
                                .background(today ? .white:Color.white.opacity(0.10))
                                .accessibilityLabel(day.formatted(date:.complete,time:.omitted)+(today ? ", сегодня":""))
                        }
                    }
                }
            }
            HStack(spacing:3) {
                Image(systemName:"clock")
                Text(date,style:.time).monospacedDigit()
            }.font(.system(.caption,design:.monospaced))
            Text("Снимок времени").font(.system(size:8,design:.monospaced)).foregroundStyle(.secondary)
        }.accessibilityElement(children:.combine)
    }
}
struct PhoneLauncherView: View {
    @Environment(\.widgetFamily) private var family
    let entry:LauncherEntry
    var body:some View {
        if [.accessoryCircular,.accessoryRectangular,.accessoryInline].contains(family) {
            RetroAccessoryLauncher(family:family,action:.timer)
        } else if family == .systemMedium {
            HStack(spacing:12) {
                StaticWidgetPet().frame(maxWidth:.infinity,maxHeight:.infinity)
                VStack(alignment:.leading,spacing:5) {
                    RetroDatePanel(date:entry.date,calendar:true,compact:true)
                    Link(destination:launchURL) {
                        Label("Таймер",systemImage:"timer").font(.system(.caption,design:.monospaced))
                    }.accessibilityLabel("Открыть управление таймером")
                    Link(destination:toolsURL) {
                        Label("Инструменты",systemImage:"wrench.and.screwdriver").font(.system(.caption2,design:.monospaced))
                    }.accessibilityLabel("Открыть инструменты")
                }.frame(maxWidth:.infinity,alignment:.leading)
            }
        } else {
            VStack(spacing:4) {
                StaticWidgetPet().frame(maxWidth:.infinity,maxHeight:.infinity)
                Image(systemName:"timer").font(.caption2).foregroundStyle(.secondary)
            }
            .accessibilityLabel("Открыть Macintosh Timer")
        }
    }
}
struct PhoneLauncher: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MacintoshTimerLauncher", provider: LauncherProvider()) { entry in
            PhoneLauncherView(entry:entry)
                .widgetURL(launchURL)
                .containerBackground(.black, for: .widget)
        }
        .configurationDisplayName("Macintosh Timer")
        .description("Питомец и быстрый переход к собственному таймеру. Средний виджет также показывает дату и снимок времени.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}
// MARK: - Macintosh Month
struct MonthGrid {
    let days:[Date?]
    let weekdays:[String]
    init(date:Date, calendar:Calendar = .autoupdatingCurrent) {
        let start=calendar.dateInterval(of:.month,for:date)?.start ?? calendar.startOfDay(for:date)
        let count=calendar.range(of:.day,in:.month,for:date)?.count ?? 1
        let offset=(calendar.component(.weekday,from:start)-calendar.firstWeekday+7)%7
        weekdays=(0..<7).map { calendar.shortStandaloneWeekdaySymbols[(calendar.firstWeekday-1+$0)%7].uppercased() }
        var result=Array<Date?>(repeating:nil,count:offset)
        result += (0..<count).map{calendar.date(byAdding:.day,value:$0,to:start)}
        result += Array<Date?>(repeating:nil,count:max(0,42-result.count))
        days=result
    }
}
/// Original block glyphs; no font download or app-private art needed.
struct MonthPixelClock:View {
    let date:Date
    private let glyphs:[Character:[String]]=[
        "0":["11111","10001","10011","10101","11001","10001","11111"],
        "1":["00100","01100","00100","00100","00100","00100","01110"],
        "2":["11111","00001","00001","11111","10000","10000","11111"],
        "3":["11111","00001","00001","01111","00001","00001","11111"],
        "4":["10001","10001","10001","11111","00001","00001","00001"],
        "5":["11111","10000","10000","11111","00001","00001","11111"],
        "6":["11111","10000","10000","11111","10001","10001","11111"],
        "7":["11111","00001","00010","00100","01000","01000","01000"],
        "8":["11111","10001","10001","11111","10001","10001","11111"],
        "9":["11111","10001","10001","11111","00001","00001","11111"],
        ":":["0","1","1","0","1","1","0"]
    ]
    private var display:String {
        let cal=Calendar.autoupdatingCurrent
        return String(format:"%02d:%02d",cal.component(.hour,from:date),cal.component(.minute,from:date))
    }
    var body:some View {
        Canvas { ctx,size in
            let chars=Array(display)
            let width=chars.reduce(0){$0+($1==":" ? 1:5)}+max(0,chars.count-1)
            let px=max(1,floor(min(size.width/CGFloat(width),size.height/7)))
            var x=floor((size.width-CGFloat(width)*px)/2)
            let y=floor((size.height-7*px)/2)
            var path=Path()
            for char in chars {
                if let rows=glyphs[char] {
                    for (r,row) in rows.enumerated() {
                        for (c,b) in row.enumerated() where b=="1" { path.addRect(CGRect(x:x+CGFloat(c)*px,y:y+CGFloat(r)*px,width:px,height:px)) }
                    }
                }
                x+=CGFloat(char==":" ? 2:6)*px
            }
            ctx.fill(path,with:.foreground)
        }
        .accessibilityLabel("Снимок времени")
        .accessibilityValue(display)
    }
}
struct RetroMonthPanel:View {
    let date:Date
    let large:Bool
    private var cal:Calendar{.autoupdatingCurrent}
    private var grid:MonthGrid{MonthGrid(date:date,calendar:cal)}
    var body:some View {
        Group {
            if large {
                VStack(spacing:8) {
                    HStack(spacing:12){clockPanel; datePanel}
                    Divider().overlay(.white.opacity(0.35))
                    monthPanel
                }
            } else {
                HStack(spacing:9) {
                    VStack(alignment:.leading,spacing:4){clockPanel; datePanel}
                        .frame(maxWidth:.infinity,alignment:.leading)
                    Rectangle().fill(.white.opacity(0.35)).frame(width:1)
                    monthPanel.frame(maxWidth:.infinity)
                }
            }
        }.foregroundStyle(.white).frame(maxWidth:.infinity,maxHeight:.infinity)
    }
    private var clockPanel:some View {
        VStack(alignment:.leading,spacing:3) {
            HStack(spacing:4) {
                Image(systemName:"clock").font(.system(size:10,weight:.semibold))
                Text("MACINTOSH").font(.system(size:9,weight:.bold,design:.monospaced))
            }.lineLimit(1).minimumScaleFactor(0.65)
            MonthPixelClock(date:date).frame(height:large ? 42:30)
            Text("СНИМОК ВРЕМЕНИ").font(.system(size:8,weight:.medium,design:.monospaced)).foregroundStyle(.white.opacity(0.75))
                .lineLimit(1).minimumScaleFactor(0.65)
        }.frame(maxWidth:.infinity,alignment:.leading)
    }
    private var datePanel:some View {
        VStack(alignment:.leading,spacing:0) {
            Text(date,format:.dateTime.day()).font(.system(size:large ? 40:28,weight:.black,design:.monospaced)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(date,format:.dateTime.weekday(.wide)).font(.system(size:large ? 14:10,weight:.semibold,design:.monospaced))
                .lineLimit(1).minimumScaleFactor(0.65)
        }.accessibilityElement(children:.combine).frame(maxWidth:.infinity,alignment:.leading)
    }
    private var monthPanel:some View {
        VStack(spacing:large ? 5:2) {
            HStack {
                Text(date,format:.dateTime.month(.wide).year()).font(.system(size:large ? 18:12,weight:.bold,design:.monospaced))
                    .lineLimit(1).minimumScaleFactor(0.65)
                Spacer(minLength:0)
                Image(systemName:"calendar").font(.system(size:large ? 13:9,weight:.semibold))
            }
            HStack(spacing:2) {
                ForEach(0..<7,id:\.self) { i in
                    Text(grid.weekdays[i]).font(.system(size:large ? 12:8,weight:.bold,design:.monospaced))
                        .lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth:.infinity)
                }
            }.foregroundStyle(.white.opacity(0.78)).accessibilityHidden(true)
            ForEach(0..<6,id:\.self) { row in
                HStack(spacing:2) {
                    ForEach(0..<7,id:\.self) { col in
                        let d=grid.days[row*7+col]
                        let today=d.map{cal.isDate($0,inSameDayAs:date)} ?? false
                        Text(d.map{String(cal.component(.day,from:$0))} ?? " ")
                            .font(.system(size:large ? 15:10,weight:today ? .black:.medium,design:.monospaced))
                            .monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                            .frame(maxWidth:.infinity,maxHeight:.infinity)
                            .foregroundStyle(today ? .black:.white)
                            .background(today ? .white:Color.white.opacity(d == nil ? 0:0.07))
                            .overlay(Rectangle().stroke(.white.opacity(today ? 1:0),lineWidth:1))
                            .accessibilityLabel(d.map{$0.formatted(date:.complete,time:.omitted)+(today ? ", today":"")} ?? "")
                            .accessibilityHidden(d == nil)
                    }
                }.frame(maxHeight:.infinity)
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
    }
}

struct PhoneDateWidgetView:View {
    @Environment(\.widgetFamily) private var family
    let date:Date
    var body:some View {
        Group {
            if [.accessoryCircular,.accessoryRectangular,.accessoryInline].contains(family) {
                RetroAccessoryDate(family:family,date:date)
            } else if family == .systemMedium || family == .systemLarge {
                RetroMonthPanel(date:date,large:family == .systemLarge)
            } else {
                RetroDatePanel(date:date,calendar:true,compact:false)
                    .frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading)
            }
        }.widgetURL(calendarURL).containerBackground(.black,for:.widget)
    }
}
struct RetroCalendarWidget: Widget {
    var body:some WidgetConfiguration {
        StaticConfiguration(kind:"MacintoshRetroCalendar",provider:LauncherProvider()) { entry in
            PhoneDateWidgetView(date:entry.date)
        }
        .configurationDisplayName("Macintosh Calendar / Month")
        .description("Full month and highlighted current day in medium/large Home Screen sizes, compact date/week accessories on Lock Screen. Clock is a labelled timeline snapshot; no personal events.")
        .supportedFamilies([.systemSmall,.systemMedium,.systemLarge,.accessoryCircular,.accessoryRectangular,.accessoryInline])
    }
}
struct PhonePetWidget:Widget {
    var body:some WidgetConfiguration {
        StaticConfiguration(kind:"MacintoshPetLauncher",provider:LauncherProvider()) { _ in
            PhonePetWidgetView()
        }
        .configurationDisplayName("Happy Mac")
        .description("Статичная поза питомца и быстрый переход к играм. Не показывает непроверенное текущее состояние.")
        .supportedFamilies([.accessoryCircular,.accessoryRectangular,.accessoryInline])
    }
}
struct PhonePetWidgetView:View {
    @Environment(\.widgetFamily) private var family
    var body:some View {
        RetroAccessoryLauncher(family:family,action:.pet)
            .widgetURL(petURL).containerBackground(.black,for:.widget)
    }
}
struct PhoneToolsWidgetView:View {
    @Environment(\.widgetFamily) private var family
    var body:some View {
        Group {
            if [.accessoryCircular,.accessoryRectangular,.accessoryInline].contains(family) {
                RetroAccessoryLauncher(family:family,action:.tools)
            } else {
                VStack(alignment:.leading,spacing:6) {
                StaticWidgetPet().frame(maxWidth:.infinity,maxHeight:.infinity)
                Link(destination:toolsURL) {
                    Label("Tools",systemImage:"wrench.and.screwdriver").font(.system(.caption,design:.monospaced))
                }.accessibilityLabel("Open local toolbox")
                Link(destination:launchURL) {
                    Label("Timer",systemImage:"timer").font(.system(.caption2,design:.monospaced))
                }.accessibilityLabel("Open local focus timer")
                }
            }
        }.widgetURL(toolsURL).containerBackground(.black,for:.widget)
    }
}
struct PhoneToolsWidget:Widget {
    var body:some WidgetConfiguration {
        StaticConfiguration(kind:"MacintoshToolsLauncher",provider:LauncherProvider()) { _ in
            PhoneToolsWidgetView()
        }
        .configurationDisplayName("Macintosh Tools")
        .description("Quick access to the local calculator, tools and focus timer. No personal data.")
        .supportedFamilies([.systemSmall,.systemMedium,.accessoryCircular,.accessoryRectangular,.accessoryInline])
    }
}

struct PhoneClockEntry:TimelineEntry {let date:Date}
struct PhoneClockProvider:TimelineProvider {
    func placeholder(in context:Context)->PhoneClockEntry {PhoneClockEntry(date:.now)}
    func getSnapshot(in context:Context,completion:@escaping(PhoneClockEntry)->Void){completion(placeholder(in:context))}
    func getTimeline(in context:Context,completion:@escaping(Timeline<PhoneClockEntry>)->Void){
        let plan=ClockWidgetPlan.entries(from:Date(),systemLive:ClockWidgetPlan.supportsSystemLiveTime)
        completion(Timeline(entries:plan.dates.map{PhoneClockEntry(date:$0)},policy:.after(plan.reload)))
    }
}
struct PhoneClockWidgetView:View {
    @Environment(\.widgetFamily) private var family
    let date:Date
    var body:some View {
        RetroClockWidgetFace(family:family,snapshot:date)
            .widgetURL(clockURL).containerBackground(.black,for:.widget)
    }
}
struct PhoneClockWidget:Widget {
    var body:some WidgetConfiguration {
        StaticConfiguration(kind:"MacintoshPhoneClock",provider:PhoneClockProvider()){entry in
            PhoneClockWidgetView(date:entry.date)
        }
        .configurationDisplayName("Macintosh Clock")
        .description("Системное время. На iOS 18 / watchOS 11 и новее Apple обновляет его автоматически; на старых версиях это обозначенный снимок времени. Нажми для открытия часов.")
        .supportedFamilies([.systemSmall,.systemMedium,.accessoryCircular,.accessoryRectangular,.accessoryInline])
    }
}
@main struct PhoneWidgetBundle: WidgetBundle {
    var body: some Widget { MacintoshLive(); PhoneLauncher(); RetroCalendarWidget(); PhoneToolsWidget(); PhonePetWidget(); PhoneClockWidget() }
}
