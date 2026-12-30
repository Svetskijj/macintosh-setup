import SwiftUI
import ActivityKit

@main struct MacintoshPhone: App {
    @StateObject private var model = TimerModel()
    @Environment(\.scenePhase) private var scenePhase
    @State private var activityUnavailable = false
    @State private var controlsVisible=false
    @State private var toolboxVisible=false
    private struct SyncKey: Hashable { let state: Session; let active: Bool }
    var body: some Scene {
        WindowGroup {
            VStack(spacing: 12) {
                Spacer()
                MobilePetScreen(model:model,controlsVisible:$controlsVisible)
                Button {toolboxVisible=true} label:{
                    Label("Инструменты",systemImage:"wrench.and.screwdriver")
                        .font(.system(.caption,design:.monospaced))
                        .frame(maxWidth:.infinity,minHeight:44)
                        .background(.white.opacity(0.10),in:Capsule())
                }.buttonStyle(.plain)
                if activityUnavailable || !ActivityAuthorizationInfo().areActivitiesEnabled {
                    Text("Таймер работает. Live Activity недоступна на этом устройстве или отключена.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(20)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color(red: 0.075, green: 0.08, blue: 0.09))
            .preferredColorScheme(.dark)
            .onOpenURL { url in
                switch MobileRoute.parse(url,expectedScheme:"macintoshcompanion") {
                case .timer: toolboxVisible=false;controlsVisible=true;model.refresh()
                case .toolbox: toolboxVisible=true
                case nil:break
                }
            }
            .sheet(isPresented:$toolboxVisible) {
                NavigationStack {
                    EmbeddedToolboxView()
                        .toolbar {ToolbarItem(placement:.cancellationAction){Button("Готово"){toolboxVisible=false}}}
                }
            }
            .task(id: SyncKey(state: model.state, active: scenePhase == .active)) {
                guard scenePhase == .active else { return }
                model.refresh()
                guard !Task.isCancelled else { return }
                await synchronize(model.state)
            }
        }
    }

    @MainActor private func synchronize(_ snapshot: Session) async {
        // A foreground task can start before a child view receives scenePhase.
        // Reconcile and reject an expired running session before requesting activity.
        if snapshot.phase == .running && !snapshot.eligibleForLiveActivity(at: Date()) {
            model.refresh()
            return
        }
        let state = SessionActivity.ContentState(
            end: snapshot.end, remaining: snapshot.seconds(at: Date()),
            duration: snapshot.duration, paused: snapshot.phase == .paused)
        activityUnavailable = false
        let content = ActivityContent(state: state, staleDate: snapshot.end)
        let active = snapshot.eligibleForLiveActivity(at: Date())
        for activity in Activity<SessionActivity>.activities {
            guard !Task.isCancelled, snapshot == model.state else { return }
            if !active || activity.attributes.sessionID != snapshot.id {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
        guard !Task.isCancelled, snapshot == model.state, active, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let existing = Activity<SessionActivity>.activities.filter { $0.attributes.sessionID == snapshot.id }
        if let activity = existing.first {
            await activity.update(content)
            for duplicate in existing.dropFirst() { await duplicate.end(nil, dismissalPolicy: .immediate) }
        } else if snapshot.phase == .running, snapshot.eligibleForLiveActivity(at: Date()) {
            do {
                _ = try Activity<SessionActivity>.request(
                    attributes: SessionActivity(sessionID: snapshot.id, symbol: snapshot.kind.symbol),
                    content: content, pushType: nil)
            } catch {
                activityUnavailable = true
                // Timer functionality does not depend on ActivityKit availability.
            }
        }
    }
}
