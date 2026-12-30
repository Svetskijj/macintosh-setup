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
/// Keep the existing Happy Mac kind and all accessory families. Home/StandBy
/// use the same safe, static pet and the existing system-backed clock plan.
struct PhonePetProvider:TimelineProvider {
    func placeholder(in context:Context)->LauncherEntry{LauncherEntry(date:.now)}
    func getSnapshot(in context:Context,completion:@escaping(LauncherEntry)->Void){completion(placeholder(in:context))}
    func getTimeline(in context:Context,completion:@escaping(Timeline<LauncherEntry>)->Void){
        let now=Date()
        let home=[WidgetFamily.systemSmall,.systemMedium].contains(context.family)
        let plan=home ? ClockWidgetPlan.entries(from:now,systemLive:ClockWidgetPlan.supportsSystemLiveTime):AccessoryDatePlan.entries(from:now)
        completion(Timeline(entries:plan.dates.map{LauncherEntry(date:$0)},policy:.after(plan.reload)))
    }
}
struct PhonePetWidget:Widget {
    var body:some WidgetConfiguration {
        StaticConfiguration(kind:"MacintoshPetLauncher",provider:PhonePetProvider()) { entry in
            PhonePetWidgetView(date:entry.date)
        }
        .configurationDisplayName("Happy Mac")
        .description("Статичный питомец, системные часы и дата на Домой или StandBy. Нажми для игр. На старых iOS часы — обозначенный снимок времени.")
        .supportedFamilies([.systemSmall,.systemMedium,.accessoryCircular,.accessoryRectangular,.accessoryInline])
    }
}
struct PhonePetWidgetView:View {
    @Environment(\.widgetFamily) private var family
    let date:Date
    var body:some View {
        Group {
            if family == .systemSmall || family == .systemMedium {
                HappyMacWidgetFace(medium:family == .systemMedium,date:date)
            }else{RetroAccessoryLauncher(family:family,action:.pet)}
        }.widgetURL(petURL).containerBackground(.black,for:.widget)
    }
}
struct HappyMacWidgetFace:View {
    let medium:Bool
    let date:Date
    private var modeText:String {
        if ClockWidgetPlan.supportsSystemLiveTime{return "HAPPY MAC"}
        return Locale.preferredLanguages.first?.hasPrefix("ru")==true ? "Снимок":"Snapshot"
    }
    private var timeDate:some View {
        VStack(alignment:medium ? .leading:.center,spacing:2){
            SystemClockWidgetText(snapshot:date)
                .font(.system(size:medium ? 40:25,weight:.bold,design:.monospaced))
                .monospacedDigit().lineLimit(1).minimumScaleFactor(0.5).widgetAccentable()
            if #available(iOS 18.0,*) {
                Text(.currentDate,format:.dateTime.weekday(.abbreviated).day().month(.abbreviated))
                    .font(.system(.caption2,design:.monospaced)).lineLimit(1).minimumScaleFactor(0.6)
            }else{
                Text(date,format:.dateTime.weekday(.abbreviated).day().month(.abbreviated))
                    .font(.system(.caption2,design:.monospaced)).lineLimit(1).minimumScaleFactor(0.6)
            }
            Text(modeText).font(.system(size:9,weight:.semibold,design:.monospaced)).lineLimit(1).minimumScaleFactor(0.6)
        }
    }
    var body:some View {
        Group {
            if medium {
                HStack(spacing:10){
                    StaticWidgetPet().frame(maxWidth:112,maxHeight:.infinity)
                    timeDate.frame(maxWidth:.infinity,alignment:.leading)
                }
            }else{
                VStack(spacing:3){
                    StaticWidgetPet().frame(maxWidth:.infinity,maxHeight:.infinity)
                    timeDate.frame(maxWidth:.infinity)
                }
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity)
        .accessibilityElement(children:.combine)
        .accessibilityHint(Locale.preferredLanguages.first?.hasPrefix("ru")==true ? "Открыть питомца и игры":"Open pet and games")
    }
}
// MARK: - Macintosh module palette (existing Tools widget kind)
struct ModulePaletteItem:Identifiable {
    let route:String
    let title:String
    let rows:[UInt32]
    var id:String{route}
    var url:URL{URL(string:"macintoshcompanion://"+route)!}
    static let all:[Self]=[
        .init(route:"calendar",title:"Календарь",rows:[0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00300C00, 0x00300C00, 0x00300C00, 0x07FFFFE0, 0x07FFFFE0, 0x06300C60, 0x06000060, 0x06000060, 0x07FFFFE0, 0x07FFFFE0, 0x067E1860, 0x067E1860, 0x06067860, 0x06067860, 0x067E1860, 0x067E1860, 0x06061860, 0x06061860, 0x067E7E60, 0x067E7E60, 0x06000060, 0x07FFFFE0, 0x07FFFFE0, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000]),
        .init(route:"camera",title:"Камера",rows:[0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x001FF800, 0x003FFC00, 0x00300C00, 0x0FF00FF0, 0x0FE007F0, 0x0C07C330, 0x0C0FE330, 0x0C1C7030, 0x0C383830, 0x0C301830, 0x0C301830, 0x0C301830, 0x0C383830, 0x0C1C7030, 0x0C0FE030, 0x0C07C030, 0x0FFFFFF0, 0x0FFFFFF0, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000]),
        .init(route:"photos",title:"Фото",rows:[0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x07FFFFE0, 0x07FFFFE0, 0x06000060, 0x06380060, 0x067C0060, 0x067C0060, 0x067C0060, 0x06380060, 0x06000060, 0x06020460, 0x06070C60, 0x060F8E60, 0x061F9E60, 0x061FDE60, 0x063FFF60, 0x067FFF60, 0x06FFFFE0, 0x07FFFFE0, 0x07FFFFE0, 0x07FFFFE0, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000]),
        .init(route:"clock",title:"Часы",rows:[0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x000FE000, 0x003FF800, 0x00711C00, 0x01C00700, 0x01818300, 0x03018180, 0x060180C0, 0x060180C0, 0x0C018060, 0x0C018060, 0x0C038060, 0x0E038060, 0x0C03C060, 0x0C007060, 0x0C001C60, 0x060004C0, 0x060000C0, 0x03000180, 0x01800300, 0x01C00700, 0x00701C00, 0x003FF800, 0x000FE000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000]),
        .init(route:"pet",title:"Happy Mac",rows:[0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x07FFFE00, 0x07FFFF00, 0x06000780, 0x060005C0, 0x067FE4E0, 0x06402460, 0x0650A460, 0x06402460, 0x06402460, 0x06402460, 0x0650A460, 0x064F2460, 0x06402460, 0x067FE460, 0x06000460, 0x06000460, 0x0673E460, 0x0673E460, 0x06000460, 0x07FFFFE0, 0x060003C0, 0x07FFFF00, 0x07FFFE00, 0x01F07800, 0x00007800, 0x00000000, 0x00000000]),
        .init(route:"timer",title:"Таймер",rows:[0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x03FFFFC0, 0x03FFFFC0, 0x00C00300, 0x00C00300, 0x007FFE00, 0x006FF600, 0x0037EC00, 0x0033CC00, 0x00181800, 0x00181800, 0x000DB000, 0x000C3000, 0x000C3000, 0x000DB000, 0x00181800, 0x00199800, 0x00300C00, 0x0033CC00, 0x0067E600, 0x006FF600, 0x00DFFB00, 0x00C00300, 0x03FFFFC0, 0x03FFFFC0, 0x00000000, 0x00000000, 0x00000000, 0x00000000]),
        .init(route:"notes",title:"Блокнот",rows:[0x00000000, 0x00000000, 0x00000000, 0x00301800, 0x00301800, 0x01FFFFC0, 0x01FFFFC0, 0x01B018C0, 0x018000C0, 0x018000C0, 0x018000C0, 0x01FFFFC0, 0x01FFFFC0, 0x018000C0, 0x018000C0, 0x01BFFCC0, 0x018000C0, 0x018000C0, 0x018000C0, 0x01BFFCC0, 0x018000C0, 0x018000C0, 0x018000C0, 0x01BFFCC0, 0x018000C0, 0x018000C0, 0x01FFFFC0, 0x01FFFFC0, 0x00000000, 0x00000000, 0x00000000, 0x00000000]),
        .init(route:"reminders",title:"Напоминания",rows:[0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x07E00000, 0x04400000, 0x06C7FFE0, 0x0547FFE0, 0x07C00000, 0x00000000, 0x00000000, 0x07E00000, 0x04400000, 0x06C7FFE0, 0x0547FFE0, 0x07C00000, 0x00000000, 0x00000000, 0x07E00000, 0x04400000, 0x06C7FFE0, 0x0547FFE0, 0x07C00000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000]),
        .init(route:"settings",title:"Настройки",rows:[0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00008000, 0x0001E000, 0x0041E000, 0x0063F000, 0x00FFFF00, 0x00FFFFC0, 0x00FFFF80, 0x00FC3F80, 0x00FB9F00, 0x07F44F00, 0x07E82780, 0x0FE827C0, 0x0FE827E0, 0x01E447E0, 0x00F38FE0, 0x00F81F00, 0x01FC3F00, 0x01FFFF00, 0x03FFFF00, 0x00FFFF00, 0x000FC600, 0x00078200, 0x00078000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000]),
        .init(route:"toolbox",title:"Инструменты",rows:[0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x001FF800, 0x001FF800, 0x00181800, 0x00181800, 0x001FF800, 0x0FFFFFF0, 0x0FFFFFF0, 0x0C000030, 0x0C000030, 0x0FFFFFF0, 0x0C03FC30, 0x0C038C30, 0x0C039C30, 0x0C07F830, 0x0C0FF030, 0x0C1F8030, 0x0C3F0030, 0x0C7E0030, 0x0CFC0030, 0x0CF80030, 0x0FFFFFF0, 0x0FFFFFF0, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000]),
        .init(route:"video",title:"Видео",rows:[0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x0FFFFFF0, 0x0FFFFFF0, 0x0C000030, 0x0C000030, 0x0C000030, 0x0C040030, 0x0C070030, 0x0C07C030, 0x0C07F030, 0x0C07C030, 0x0C070030, 0x0C040030, 0x0C000030, 0x0C000030, 0x0C000030, 0x0FFFFFF0, 0x0FFFFFF0, 0x00000000, 0x00000000, 0x001FFC00, 0x001FFC00, 0x00000000, 0x00000000, 0x00000000, 0x00000000]),
        .init(route:"keyboard",title:"Клавиатура",rows:[0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x1FFFFFF8, 0x1FFFFFF8, 0x18000018, 0x1B333318, 0x1B333318, 0x18000018, 0x18000018, 0x1B333318, 0x1B333318, 0x18000018, 0x18000018, 0x1B3FFE78, 0x1B3FFE78, 0x18000018, 0x18000018, 0x1FFFFFF8, 0x1FFFFFF8, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000, 0x00000000])
    ]
}
struct ModulePaletteTile:View {
    let item:ModulePaletteItem
    let large:Bool
    var body:some View {
        VStack(spacing:2){
            Canvas{ctx,size in
                let px=min(size.width,size.height)/32
                let x0=(size.width-32*px)/2,y0=(size.height-32*px)/2
                var path=Path()
                for(y,row) in item.rows.enumerated(){for x in 0..<32 where row & (UInt32(1) << UInt32(31-x)) != 0{
                    path.addRect(CGRect(x:x0+CGFloat(x)*px,y:y0+CGFloat(y)*px,width:px,height:px))
                }}
                ctx.fill(path,with:.foreground)
            }.frame(width:large ? 34:25,height:large ? 34:25).accessibilityHidden(true)
            Text(item.title).font(.system(size:large ? 11:10,weight:.semibold,design:.monospaced))
                .lineLimit(1).minimumScaleFactor(0.65)
        }.frame(maxWidth:.infinity,minHeight:large ? 54:40)
            .overlay(Rectangle().stroke(.foreground.opacity(0.28),lineWidth:1))
            .accessibilityElement(children:.ignore).accessibilityLabel("Открыть "+item.title)
    }
}
/// All tiles are independent native WidgetKit Links in medium/large families.
struct PhoneModulePaletteView:View {
    let large:Bool
    private var modules:[ModulePaletteItem]{Array(ModulePaletteItem.all.prefix(large ? 12:6))}
    var body:some View {
        VStack(alignment:.leading,spacing:4){
            HStack(spacing:3){
                Image(systemName:"square.grid.2x2").font(.caption2)
                Text("MACINTOSH MODULES").font(.system(.caption2,design:.monospaced).weight(.bold))
                Spacer(minLength:0)
            }.lineLimit(1).minimumScaleFactor(0.65)
            ForEach(0..<(large ? 4:2),id:\.self){row in
                HStack(spacing:4){
                    ForEach(0..<3,id:\.self){col in
                        let item=modules[row*3+col]
                        Link(destination:item.url){ModulePaletteTile(item:item,large:large)}
                    }
                }
            }
        }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.leading)
    }
}

struct PhoneToolsWidgetView:View {
    @Environment(\.widgetFamily) private var family
    var body:some View {
        Group {
            if [.accessoryCircular,.accessoryRectangular,.accessoryInline].contains(family) {
                RetroAccessoryLauncher(family:family,action:.tools)
            } else if family == .systemMedium || family == .systemLarge {
                PhoneModulePaletteView(large:family == .systemLarge)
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
struct StaticModulePaletteProvider:TimelineProvider {
    func placeholder(in context:Context)->LauncherEntry{LauncherEntry(date:.now)}
    func getSnapshot(in context:Context,completion:@escaping(LauncherEntry)->Void){completion(placeholder(in:context))}
    func getTimeline(in context:Context,completion:@escaping(Timeline<LauncherEntry>)->Void){
        completion(Timeline(entries:[LauncherEntry(date:.now)],policy:.never))
    }
}
struct PhoneToolsWidget:Widget {
    var body:some WidgetConfiguration {
        StaticConfiguration(kind:"MacintoshToolsLauncher",provider:StaticModulePaletteProvider()) { _ in
            PhoneToolsWidgetView()
        }
        .configurationDisplayName("Macintosh Modules")
        .description("Средний и большой виджет с отдельными переходами в модули. Маленький и Lock Screen открывают инструменты. Не показывает личные данные.")
        .supportedFamilies([.systemSmall,.systemMedium,.systemLarge,.accessoryCircular,.accessoryRectangular,.accessoryInline])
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
