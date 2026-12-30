import SwiftUI

@MainActor final class TimerModel: ObservableObject {
    @Published private(set) var state: Session
    private let defaults: UserDefaults
    private let key = "session-v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: key), let stored = try? JSONDecoder().decode(Session.self, from: data), stored.isValid {
            state = stored
        } else { state = Session() }
        refresh()
    }
    func refresh() { mutate { $0.reconcile(at: Date()) } }
    func select(_ kind: Session.Kind) { mutate { $0.select(kind) } }
    func toggle() { mutate { $0.toggle(at: Date()) } }
    func reset() { mutate { $0.reset() } }
    private func mutate(_ operation: (inout Session) -> Void) {
        var next = state
        operation(&next)
        guard next != state else { return }
        state = next
        if let data = try? JSONEncoder().encode(next) { defaults.set(data, forKey: key) }
    }
}

/// Monochrome segmented countdown, not an audio waveform.
struct PixelTimerProgress: View {
    let fraction: Double
    private var clamped: Double { fraction.isFinite ? max(0, min(1, fraction)) : 0 }
    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<12, id: \.self) { index in
                let fill = max(0, min(1, clamped * 12 - Double(index)))
                GeometryReader { proxy in
                    ZStack(alignment: .bottom) {
                        Rectangle().fill(.white.opacity(0.13))
                        Rectangle().fill(.white.opacity(0.92))
                            .frame(height: proxy.size.height * CGFloat(fill))
                    }
                }
            }
        }
        .frame(height: 13)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Остаток времени")
        .accessibilityValue(Text(clamped, format: .percent.precision(.fractionLength(0))))
    }
}

struct TimerView: View {
    @ObservedObject var model: TimerModel
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.scenePhase) private var phase

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                ForEach(Session.Kind.allCases, id: \.self) { kind in
                    Button { model.select(kind) } label: {
                        Image(systemName: kind.symbol)
                            .font(.system(size: 16, weight: .semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(model.state.kind == kind ? Color.white.opacity(0.22) : Color.white.opacity(0.07), in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(kind.label)
                    .accessibilityAddTraits(model.state.kind == kind ? .isSelected : [])
                    .disabled(model.state.phase == .running || model.state.phase == .paused)
                }
            }
            TimelineView(.periodic(from: .now, by: 1)) { context in
                let seconds = model.state.seconds(at: context.date)
                let progress = Double(seconds) / Double(model.state.duration)
                VStack(spacing: 2) {
                    ZStack {
                        Circle().strokeBorder(.white.opacity(0.12), lineWidth: 3)
                        Circle().trim(from: 0, to: progress)
                            .stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                            .padding(1.5)
                        Text(String(format: "%02d:%02d", seconds/60, seconds%60))
                            .font(.system(.title2, design: .monospaced).weight(.medium))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .minimumScaleFactor(0.55)
                            .padding(10)
                            .accessibilityLabel("Осталось \(seconds / 60) мин \(seconds % 60) сек")
                    }
                    .aspectRatio(1, contentMode: .fit)
                    #if os(watchOS)
                    .frame(maxHeight: 92)
                    #else
                    .frame(maxHeight: 260)
                    #endif
                    PixelTimerProgress(fraction: progress)
                    Text(model.state.phase == .finished ? "Готово" : model.state.kind.label)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.3), value: seconds)
                .onChange(of: seconds) { _, value in if value == 0 { model.refresh() } }
            }
            HStack(spacing: 10) {
                Button(action: model.toggle) {
                    Image(systemName: model.state.phase == .running ? "pause.fill" : "play.fill")
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(.black)
                        .background(.white, in: Capsule())
                }
                .accessibilityLabel(model.state.phase == .running ? "Пауза" : "Запустить")
                Button(action: model.reset) {
                    Image(systemName: "arrow.counterclockwise")
                        .frame(width: 48, height: 44)
                        .background(.white.opacity(0.13), in: Capsule())
                }
                .accessibilityLabel("Сбросить")
            }
            .buttonStyle(.plain)
        }
        .padding(8)
        .onChange(of: phase) { _, new in if new == .active { model.refresh() } }
    }
}
