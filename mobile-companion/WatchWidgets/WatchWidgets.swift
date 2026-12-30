import SwiftUI
import WidgetKit
private let launchURL = URL(string: "macintoshwatch://timer")!
private let toolsURL = URL(string:"macintoshwatch://toolbox")!
private let calendarURL = URL(string:"macintoshwatch://calendar")!
private let petURL = URL(string:"macintoshwatch://pet")!
struct WatchEntry: TimelineEntry { let date: Date }
struct WatchProvider: TimelineProvider {
    func placeholder(in context: Context) -> WatchEntry { WatchEntry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (WatchEntry) -> Void) { completion(placeholder(in: context)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<WatchEntry>) -> Void) {
        let plan=AccessoryDatePlan.entries(from:Date())
        completion(Timeline(entries:plan.dates.map{WatchEntry(date:$0)},policy:.after(plan.reload)))
    }
}
struct WatchPetGlanceView:View {
    @Environment(\.widgetFamily) private var family
    let date:Date
    var body:some View {RetroAccessoryLauncher(family:family,action:.timer)}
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
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}
struct WatchCalendarView:View {
    @Environment(\.widgetFamily) private var family
    let date:Date
    var body:some View {RetroAccessoryDate(family:family,date:date)}
}
struct WatchCalendar:Widget {
    var body:some WidgetConfiguration {
        StaticConfiguration(kind:"MacintoshWatchCalendar",provider:WatchProvider()) { entry in
            WatchCalendarView(date:entry.date)
                .widgetURL(calendarURL)
                .containerBackground(.black,for:.widget)
        }
        .configurationDisplayName("Macintosh Calendar")
        .description("Системная дата и неделя без доступа к личному календарю.")
        .supportedFamilies([.accessoryCircular,.accessoryRectangular,.accessoryInline])
    }
}
struct WatchActionView:View {
    @Environment(\.widgetFamily) private var family
    let action:RetroAccessoryAction
    var body:some View {RetroAccessoryLauncher(family:family,action:action)}
}
struct WatchTools:Widget {
    var body:some WidgetConfiguration {
        StaticConfiguration(kind:"MacintoshWatchTools",provider:WatchProvider()) { _ in
            WatchActionView(action:.tools)
                .widgetURL(toolsURL)
                .containerBackground(.black,for:.widget)
        }
        .configurationDisplayName("Macintosh Tools")
        .description("Быстрый переход к собственным инструментам.")
        .supportedFamilies([.accessoryCircular,.accessoryRectangular,.accessoryInline])
    }
}
struct WatchPet:Widget {
    var body:some WidgetConfiguration {
        StaticConfiguration(kind:"MacintoshWatchPetLauncher",provider:WatchProvider()) { _ in
            WatchActionView(action:.pet)
                .widgetURL(petURL)
                .containerBackground(.black,for:.widget)
        }
        .configurationDisplayName("Happy Mac")
        .description("Статичный питомец и быстрый переход к играм; не показывает непроверенное состояние.")
        .supportedFamilies([.accessoryCircular,.accessoryRectangular,.accessoryInline])
    }
}
@main struct WatchWidgetBundle: WidgetBundle {
    var body: some Widget { WatchGlance(); WatchCalendar(); WatchTools(); WatchPet() }
}
