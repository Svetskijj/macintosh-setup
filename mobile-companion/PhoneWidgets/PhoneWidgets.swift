import SwiftUI
import WidgetKit
import ActivityKit

private let launchURL = URL(string: "macintoshcompanion://timer")!
private let toolsURL = URL(string: "macintoshcompanion://toolbox")!
private let calendarURL = URL(string:"macintoshcompanion://calendar")!
private let petURL = URL(string:"macintoshcompanion://pet")!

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
struct PhoneDateWidgetView:View {
    @Environment(\.widgetFamily) private var family
    let date:Date
    var body:some View {
        Group {
            if [.accessoryCircular,.accessoryRectangular,.accessoryInline].contains(family) {
                RetroAccessoryDate(family:family,date:date)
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
        .configurationDisplayName("Macintosh Calendar")
        .description("Системная дата и неделя. Домашний виджет также показывает снимок времени. Без личных событий; нажми для перехода к календарю.")
        .supportedFamilies([.systemSmall,.systemMedium,.accessoryCircular,.accessoryRectangular,.accessoryInline])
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
@main struct PhoneWidgetBundle: WidgetBundle {
    var body: some Widget { MacintoshLive(); PhoneLauncher(); RetroCalendarWidget(); PhoneToolsWidget(); PhonePetWidget() }
}
