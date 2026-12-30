import SwiftUI
import ActivityKit

@main struct MacintoshPhone: App {
    @StateObject private var model = TimerModel()
    @Environment(\.scenePhase) private var scenePhase
    @State private var activityUnavailable = false
    @State private var controlsVisible=false
    @State private var toolboxVisible=false
    @State private var toolboxPage:ToolPage = .calc
    @State private var toolboxNavigationToken=UUID()
    @State private var cameraVisible=false
    @State private var videoVisible=false
    @State private var photosVisible=false
    @State private var settingsVisible=false
    @State private var playgroundVisible=false
    @State private var calendarVisible=false
    @State private var remindersVisible=false
    @State private var broVisible=false
    @State private var keyboardVisible=false
    @AppStorage("mobileContrast") private var highContrast=false
    private struct SyncKey: Hashable { let state: Session; let active: Bool }
    var body: some Scene {
        WindowGroup {
            ScrollView {
              VStack(spacing: 12) {
                Button {toolboxPage = .clock;toolboxNavigationToken=UUID();toolboxVisible=true} label:{
                    GraphiteLiveClock(compact:true,showSettings:false)
                }.buttonStyle(.plain).accessibilityHint("Открыть Macintosh Clock")
                MobilePetScreen(model:model,controlsVisible:$controlsVisible)
                Button {toolboxPage = .calc;toolboxNavigationToken=UUID();toolboxVisible=true} label:{
                    Label("Инструменты",systemImage:"wrench.and.screwdriver")
                        .font(.system(.caption,design:.monospaced))
                        .frame(maxWidth:.infinity,minHeight:44)
                        .background(.white.opacity(0.10),in:Capsule())
                }.buttonStyle(.plain)
                Button {playgroundVisible=true} label:{
                    Label("Игры с питомцем",systemImage:"gamecontroller").frame(maxWidth:.infinity,minHeight:44)
                }.buttonStyle(.bordered)
                HStack(spacing:8) {
                    Button {cameraVisible=true} label:{Label("Камера",systemImage:"camera").frame(maxWidth:.infinity,minHeight:44)}
                    Button {settingsVisible=true} label:{Label("Настройки",systemImage:"gearshape").frame(maxWidth:.infinity,minHeight:44)}
                }.buttonStyle(.bordered)
                HStack(spacing:8) {
                    Button {videoVisible=true} label:{Label("Видео",systemImage:"video").frame(maxWidth:.infinity,minHeight:44)}
                    Button {photosVisible=true} label:{Label("Фото",systemImage:"photo").frame(maxWidth:.infinity,minHeight:44)}
                }.buttonStyle(.bordered)
                HStack(spacing:8) {
                    Button {calendarVisible=true} label:{Label("Календарь",systemImage:"calendar").frame(maxWidth:.infinity,minHeight:44)}
                    Button {remindersVisible=true} label:{Label("Напоминания",systemImage:"checklist").frame(maxWidth:.infinity,minHeight:44)}
                }.buttonStyle(.bordered)
                Button {keyboardVisible=true} label:{Label("Keyboard",systemImage:"keyboard").frame(maxWidth:.infinity,minHeight:44)}.buttonStyle(.bordered)
                Button {broVisible=true} label:{Label("Bro",systemImage:"bubble.left.and.bubble.right").frame(maxWidth:.infinity,minHeight:44)}.buttonStyle(.bordered)
                if activityUnavailable || !ActivityAuthorizationInfo().areActivitiesEnabled {
                    Text("Таймер работает. Live Activity недоступна на этом устройстве или отключена.")
                        .font(.caption).foregroundStyle(.secondary)
                }
              }.padding(20)
            }
            .contentMargins(.vertical,8,for:.scrollContent)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(highContrast ? Color.black : Color(red: 0.075, green: 0.08, blue: 0.09))
            .preferredColorScheme(.dark)
            .onOpenURL { url in
                switch MobileRoute.parse(url,expectedScheme:"macintoshcompanion") {
                case .timer: toolboxVisible=false;controlsVisible=true;model.refresh()
                case .toolbox: toolboxPage = .calc;toolboxNavigationToken=UUID();toolboxVisible=true
                case .clock: calendarVisible=false; playgroundVisible=false;controlsVisible=false;toolboxPage = .clock;toolboxNavigationToken=UUID();toolboxVisible=true
                case .calendar: toolboxVisible=false; playgroundVisible=false; controlsVisible=false; calendarVisible=true
                case .pet: toolboxVisible=false; calendarVisible=false; controlsVisible=false; playgroundVisible=true
                case nil:break
                }
            }
            .sheet(isPresented:$keyboardVisible){KeyboardGuideView()}
            .sheet(isPresented:$broVisible){BroMobileView()}
            .sheet(isPresented:$calendarVisible){GraphiteCalendarView(demo:false)}
            .sheet(isPresented:$remindersVisible){GraphiteRemindersView(demo:false)}
            .sheet(isPresented:$playgroundVisible){
                NavigationStack {
                    HappyMacPlayground { mood in PlaygroundSprite(mood:mood) }
                        .toolbar {ToolbarItem(placement:.cancellationAction){Button("Готово"){playgroundVisible=false}}}
                }
            }
            .sheet(isPresented:$cameraVisible){StillCameraView()}
            .sheet(isPresented:$videoVisible){VideoCameraView()}
            .sheet(isPresented:$photosVisible){SelectedPhotosView()}
            .sheet(isPresented:$settingsVisible){CompanionSettingsView(model:model)}
            .sheet(isPresented:$toolboxVisible) {
                NavigationStack {
                    EmbeddedToolboxView(initialPage:toolboxPage).id(toolboxNavigationToken)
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
