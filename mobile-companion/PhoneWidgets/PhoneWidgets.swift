import SwiftUI
import WidgetKit
import ActivityKit

private let launchURL = URL(string: "macintoshcompanion://timer")!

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

struct LauncherEntry: TimelineEntry { let date: Date }
struct LauncherProvider: TimelineProvider {
    func placeholder(in context: Context) -> LauncherEntry { LauncherEntry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (LauncherEntry) -> Void) { completion(placeholder(in: context)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<LauncherEntry>) -> Void) {
        completion(Timeline(entries: [placeholder(in: context)], policy: .never))
    }
}
struct PhoneLauncher: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "MacintoshTimerLauncher", provider: LauncherProvider()) { _ in
            VStack(spacing:4) {
                StaticWidgetPet().frame(maxWidth:.infinity,maxHeight:.infinity)
                Image(systemName:"timer").font(.caption2).foregroundStyle(.secondary)
            }
            .widgetURL(launchURL)
            .accessibilityLabel("Открыть Macintosh Timer")
            .containerBackground(.black, for: .widget)
        }
        .configurationDisplayName("Macintosh Timer")
        .description("Быстро открыть собственный таймер.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
    }
}
@main struct PhoneWidgetBundle: WidgetBundle {
    var body: some Widget { MacintoshLive(); PhoneLauncher() }
}
