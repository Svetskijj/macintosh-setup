import SwiftUI
import WidgetKit
private let launchURL = URL(string: "macintoshwatch://timer")!
private let toolsURL = URL(string:"macintoshwatch://toolbox")!
struct WatchEntry: TimelineEntry { let date: Date }
struct WatchProvider: TimelineProvider {
    func placeholder(in context: Context) -> WatchEntry { WatchEntry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (WatchEntry) -> Void) { completion(placeholder(in: context)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<WatchEntry>) -> Void) {
        let now=Date(),cal=Calendar.autoupdatingCurrent
        let next=cal.date(byAdding:.hour,value:1,to:cal.dateInterval(of:.hour,for:now)?.start ?? now) ?? now.addingTimeInterval(3600)
        let dates=[now]+(0..<8).compactMap{cal.date(byAdding:.hour,value:$0,to:next)}
        completion(Timeline(entries:dates.map{WatchEntry(date:$0)},policy:.after(next.addingTimeInterval(8*3600))))
    }
}
struct WatchPetGlanceView:View {
    @Environment(\.widgetFamily) private var family
    let date:Date
    var body:some View {
        if family == .accessoryRectangular {
            HStack(spacing:5) {
                StaticWidgetPet().frame(width:30,height:32)
                VStack(alignment:.leading,spacing:2) {
                    Text(date,format:.dateTime.weekday(.abbreviated).day().month(.abbreviated)).font(.system(.caption2,design:.monospaced)).lineLimit(1)
                    Label("Таймер",systemImage:"timer").font(.caption2)
                }
            }
        } else {
            StaticWidgetPet().frame(maxWidth:.infinity,maxHeight:.infinity)
        }
    }
}
struct WatchGlance: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MacintoshWatchLauncher", provider: WatchProvider()) { entry in
            WatchPetGlanceView(date:entry.date)
            .widgetURL(launchURL)
            .accessibilityLabel("Открыть таймер")
            .containerBackground(.black, for: .widget)
        }
        .configurationDisplayName("Macintosh Timer")
        .description("Быстрое открытие таймера с циферблата или Smart Stack.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular])
    }
}
struct WatchCalendar:Widget {
    var body:some WidgetConfiguration {
        StaticConfiguration(kind:"MacintoshWatchCalendar",provider:WatchProvider()) { entry in
            VStack(alignment:.leading,spacing:2) {
                Text(entry.date,format:.dateTime.weekday(.abbreviated).month(.abbreviated)).font(.system(.caption2,design:.monospaced))
                Text(entry.date,format:.dateTime.day()).font(.system(.title2,design:.monospaced)).monospacedDigit()
            }
            .widgetURL(launchURL)
            .accessibilityLabel(entry.date.formatted(date:.complete,time:.omitted))
            .containerBackground(.black,for:.widget)
        }
        .configurationDisplayName("Macintosh Calendar")
        .description("Системная дата без доступа к личному календарю.")
        .supportedFamilies([.accessoryRectangular])
    }
}
struct WatchTools:Widget {
    var body:some WidgetConfiguration {
        StaticConfiguration(kind:"MacintoshWatchTools",provider:WatchProvider()) { _ in
            HStack(spacing:4) {
                StaticWidgetPet().frame(width:26,height:28)
                Image(systemName:"wrench.and.screwdriver").font(.caption2)
            }
            .widgetURL(toolsURL)
            .accessibilityLabel("Открыть инструменты")
            .containerBackground(.black,for:.widget)
        }
        .configurationDisplayName("Macintosh Tools")
        .description("Быстрый переход к калькулятору, времени и дате.")
        .supportedFamilies([.accessoryCircular,.accessoryRectangular])
    }
}
@main struct WatchWidgetBundle: WidgetBundle {
    var body: some Widget { WatchGlance(); WatchCalendar(); WatchTools() }
}
