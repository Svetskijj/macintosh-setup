import SwiftUI
import WidgetKit
private let launchURL = URL(string: "macintoshwatch://timer")!
struct WatchEntry: TimelineEntry { let date: Date }
struct WatchProvider: TimelineProvider {
    func placeholder(in context: Context) -> WatchEntry { WatchEntry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (WatchEntry) -> Void) { completion(placeholder(in: context)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<WatchEntry>) -> Void) {
        completion(Timeline(entries: [placeholder(in: context)], policy: .never))
    }
}
struct WatchGlance: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MacintoshWatchLauncher", provider: WatchProvider()) { _ in
            VStack(spacing: 2) {
                StaticWidgetPet().frame(maxWidth:.infinity,maxHeight:.infinity)
            }
            .widgetURL(launchURL)
            .accessibilityLabel("Открыть таймер")
            .containerBackground(.black, for: .widget)
        }
        .configurationDisplayName("Macintosh Timer")
        .description("Быстрое открытие таймера с циферблата или Smart Stack.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular])
    }
}
@main struct WatchWidgetBundle: WidgetBundle {
    var body: some Widget { WatchGlance() }
}
