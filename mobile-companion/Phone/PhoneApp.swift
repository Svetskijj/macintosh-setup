import SwiftUI
import ActivityKit
import AppIntents

@main struct MacintoshPhone: App {
    @StateObject private var model = TimerModel()
    @Environment(\.scenePhase) private var scenePhase
    @State private var activityUnavailable = false
    @StateObject private var moduleRouter=ModuleLaunchRouter.shared
    @State private var activeModule:ModuleLaunchRequest?
    @AppStorage("mobileContrast") private var highContrast=false
    @AppStorage("home-modules-visible-v1") private var homeModules=true
    @AppStorage("home-shortcuts-visible-v1") private var homeShortcuts=true
    private struct SyncKey: Hashable { let state: Session; let active: Bool }
    var body: some Scene {
        WindowGroup {
            ScrollView {
              VStack(spacing: 14) {
                MobilePetScreen(model:model,foregroundVisible:activeModule==nil,
                    openGames:{openModule(.pet)},openTimer:{openModule(.timer)},openClock:{openModule(.clock)})
                if homeModules {
                HStack{Text("МОДУЛИ").font(.custom("GraphitePixelDisplay-Regular",size:15,relativeTo:.headline));Spacer(minLength:0)}
                LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:7) {
                    moduleButton("Календарь","calendar",.calendar)
                    moduleButton("Напоминания","checklist",.reminders)
                    moduleButton("Камера","camera",.camera)
                    moduleButton("Фото","photo",.photos)
                    moduleButton("Видео","video",.video)
                    moduleButton("Блокнот","note.text",.notes)
                    moduleButton("Инструменты","wrench.and.screwdriver",.toolbox)
                    moduleButton("Клавиатура","keyboard",.keyboard)
                    moduleButton("Бро","bubble.left.and.bubble.right",.bro)
                }
                }
                moduleButton("Настройки","gearshape",.settings)
                if homeShortcuts {
                    ShortcutsLink()
                    Text("Отдельные значки: Команды → открыть модуль Macintosh → добавить на экран Домой.").font(.caption2).foregroundStyle(.secondary)
                }
              }.padding(20)
            }
            .contentMargins(.vertical,8,for:.scrollContent)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(highContrast ? Color.black : Color(red: 0.075, green: 0.08, blue: 0.09))
            .preferredColorScheme(.dark)
            .onOpenURL { url in
                if let route=MobileRoute.parse(url,expectedScheme:"macintoshcompanion"){openModule(route)}
            }
            .onChange(of:moduleRouter.pending,initial:true){_,ticket in
                if let ticket {Task{@MainActor in
                    if let route=moduleRouter.consume(ticket){openModule(route)}
                }}
            }
            .sheet(item:$activeModule){ request in
                moduleSheet(request.route).id(request.id)
            }
            .task(id: SyncKey(state: model.state, active: scenePhase == .active)) {
                guard scenePhase == .active else { return }
                model.refresh()
                guard !Task.isCancelled else { return }
                await synchronize(model.state)
            }
        }
    }

    private func moduleButton(_ title:String,_ symbol:String,_ route:MobileRoute)->some View {
        Button{openModule(route)}label:{
            Label(title,systemImage:symbol)
                .font(.system(.caption,design:.monospaced))
                .lineLimit(1).minimumScaleFactor(0.65)
                .frame(maxWidth:.infinity,minHeight:44)
        }.buttonStyle(.bordered).tint(.white)
    }
    @MainActor private func openModule(_ route:MobileRoute){
        guard route.supported(on:.phone) else{return}
        if route == .timer {model.refresh()}
        activeModule=ModuleLaunchRequest(route:route)
    }
    @ViewBuilder private func moduleSheet(_ route:MobileRoute)->some View {
        switch route {
        case .keyboard:KeyboardGuideView()
        case .bro:BroMobileView()
        case .calendar:GraphiteCalendarView(demo:false)
        case .reminders:GraphiteRemindersView(demo:false)
        case .pet:
            NavigationStack {
                HappyMacPlayground(openModule:{openModule($0)},chooseTimer:{kind in
                    guard HMPScenarioTimerPolicy.canSelect(model.state.phase) else{return false}
                    model.select(kind);return true
                }) { mood,replay in PlaygroundSprite(mood:mood,replay:replay) }
                    .toolbar{ToolbarItem(placement:.cancellationAction){Button("Готово"){activeModule=nil}}}
            }
        case .camera:StillCameraView()
        case .video:VideoCameraView()
        case .photos:SelectedPhotosView()
        case .settings:CompanionSettingsView(model:model)
        case .toolbox,.clock,.notes:
            NavigationStack {
                EmbeddedToolboxView(initialPage:route == .clock ? .clock:route == .notes ? .notes:.calc).id(route)
                    .toolbar{ToolbarItem(placement:.cancellationAction){Button("Готово"){activeModule=nil}}}
            }
        case .timer:
            NavigationStack {
                ScrollView {
                    VStack(spacing:12){
                        TimerView(model:model)
                        if activityUnavailable || !ActivityAuthorizationInfo().areActivitiesEnabled {
                            Text("Таймер работает. Live Activity недоступна на этом устройстве или отключена.")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }.padding(14)
                }.navigationTitle("Таймер")
                 .toolbar{ToolbarItem(placement:.cancellationAction){Button("Готово"){activeModule=nil}}}
            }.preferredColorScheme(.dark)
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
