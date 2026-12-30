import SwiftUI
import ActivityKit
import AppIntents
import UIKit

@main struct MacintoshPhone: App {
    @StateObject private var model = TimerModel()
    @Environment(\.scenePhase) private var scenePhase
    @State private var activityUnavailable = false
    @StateObject private var moduleRouter=ModuleLaunchRouter.shared
    @State private var activeModule:ModuleLaunchRequest?
    @StateObject private var chargingStatus=DeviceStatusModel()
    @State private var chargingGate=ChargingClockGate()
    @State private var petHomeBusy=false
    @State private var chargingAutomatic=false
    @AppStorage("charging-clock-auto-v1") private var chargingAuto=false
    private var chargingObservationActive:Bool{chargingAuto && activeModule==nil && scenePhase == .active}
    private var canOpenChargingClock:Bool{model.state.phase != .running && model.state.phase != .paused}
    @State private var showModuleList=false
    @State private var showShortcutGuide=false
    @AppStorage("mobileContrast") private var highContrast=false
    @AppStorage("home-modules-visible-v1") private var homeModules=true
    @AppStorage(AssistantPreferences.visibilityKey) private var assistantVisibility="automatic"
    @AppStorage(AssistantPreferences.nameKey) private var assistantName=""
    private var showAssistant:Bool {
        // AppStorage visibility changes redraw the home; migration checks only
        // the app's own existing keys, never exposes or modifies their values.
        AssistantPreferences.visible(assistantVisibility,
            legacyRoute:UserDefaults.standard.string(forKey:AssistantPreferences.routeKey) ?? "",
            hasDraft:!(UserDefaults.standard.string(forKey:AssistantPreferences.draftKey) ?? "").isEmpty)
    }
    @AppStorage("home-shortcuts-visible-v1") private var homeShortcuts=true
    private struct SyncKey: Hashable { let state: Session; let active: Bool }
    var body: some Scene {
        WindowGroup {
            ScrollView {
              VStack(spacing: 14) {
                MobilePetScreen(model:model,foregroundVisible:activeModule==nil,homeInteractionBusy:$petHomeBusy,
                    openGames:{openModule(.pet)},openTimer:{openModule(.timer)},openClock:{openModule(.clock)})
                moduleButton("Здоровье","heart.text.square",.health)
                VStack(alignment:.leading,spacing:6) {
                    Text("Устройство").font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
                    AccessibleModuleGrid {
                        moduleButton("Система","gauge.with.dots.needle.67percent",.care)
                        moduleButton("Настройки","gearshape",.settings)
                    }
                    moduleButton("Часы на зарядке","clock",.chargingClock)
                        .disabled(!canOpenChargingClock)
                        .accessibilityHint(canOpenChargingClock ? "Экран часов в приложении":"Сначала завершите активный таймер")
                    Toggle("Авто при зарядке",isOn:Binding(get:{chargingAuto},set:{enabled in
                            if enabled && !chargingAuto{chargingGate.explicitlyEnabled()}
                            chargingAuto=enabled
                        })).font(.body)
                        .frame(minHeight:44).accessibilityHint("Только на главной, когда таймер не работает")
                }.accessibilityElement(children:.contain)
                if homeModules {
                Button{showModuleList.toggle()}label:{
                    HStack{Label("Все модули",systemImage:"square.grid.2x2");Spacer();Image(systemName:showModuleList ? "chevron.up":"chevron.down")}
                        .font(.caption.weight(.semibold)).frame(maxWidth:.infinity,minHeight:44)
                }.buttonStyle(.bordered)
                 .accessibilityValue(showModuleList ? "Развёрнуто":"Свёрнуто")
                if showModuleList {
                AccessibleModuleGrid {
                    moduleButton("Календарь","calendar",.calendar)
                    moduleButton("Напоминания","checklist",.reminders)
                    moduleButton("Камера","camera",.camera)
                    moduleButton("Фото","photo",.photos)
                    moduleButton("Видео","video",.video)
                    moduleButton("Блокнот","note.text",.notes)
                    moduleButton("Инструменты","wrench.and.screwdriver",.toolbox)
                    moduleButton("Клавиатура","keyboard",.keyboard)
                    if showAssistant {moduleButton(AssistantPreferences.displayName(assistantName),"bubble.left.and.bubble.right",.bro)}
                }
                }
                }
                if homeShortcuts {
                    Button{showShortcutGuide.toggle()}label:{
                        HStack{Label("Ярлыки на экране Домой",systemImage:"square.on.square");Spacer();Image(systemName:showShortcutGuide ? "chevron.up":"chevron.down")}
                            .font(.caption.weight(.semibold)).frame(maxWidth:.infinity,minHeight:44)
                    }.buttonStyle(.bordered).accessibilityValue(showShortcutGuide ? "Развёрнуто":"Свёрнуто")
                    if showShortcutGuide {
                        ShortcutsLink()
                        Text("Команды → открыть модуль Macintosh → добавить на экран Домой.").font(.caption2).foregroundStyle(.secondary)
                    }
                }
              }.padding(20)
            }
            .contentMargins(.vertical,8,for:.scrollContent)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(highContrast ? Color.black : Color(red: 0.075, green: 0.08, blue: 0.09))
            .preferredColorScheme(.dark)
            .onOpenURL { url in
                if activeModule==nil,let route=MobileRoute.parse(url,expectedScheme:"macintoshcompanion"){openModule(route)}
            }
            .onChange(of:moduleRouter.pending,initial:true){_,ticket in
                if let ticket {Task{@MainActor in
                    if let route=moduleRouter.consume(ticket),activeModule==nil{openModule(route)}
                }}
            }
            .task(id:chargingObservationActive) {
                guard chargingObservationActive else{chargingStatus.stop();return}
                chargingStatus.start(batteryOnly:true)
                evaluateChargingClock()
                while !Task.isCancelled {
                    do{try await Task.sleep(nanoseconds:10_000_000_000)}catch{return}
                    guard !Task.isCancelled && chargingObservationActive else{return}
                    chargingStatus.sampleBattery();evaluateChargingClock()
                }
            }
            .onChange(of:chargingObservationActive){_,active in if !active{chargingStatus.stop()}}
            .onChange(of:chargingStatus.charge){_,_ in evaluateChargingClock()}
            .onChange(of:model.state.phase){_,_ in evaluateChargingClock()}
            .onChange(of:petHomeBusy){_,busy in if !busy{evaluateChargingClock()}}
            .onDisappear{chargingStatus.stop()}
            .onReceive(NotificationCenter.default.publisher(for:UIDevice.batteryStateDidChangeNotification)){_ in
                if chargingObservationActive{chargingStatus.sampleBattery();evaluateChargingClock()}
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
                .lineLimit(2)
                .frame(maxWidth:.infinity,minHeight:44)
        }.buttonStyle(.bordered).tint(.white).accessibilityLabel(title)
    }
    @MainActor private func evaluateChargingClock(){
        let power=ChargingClockPower(rawValue:chargingStatus.charge.rawValue) ?? .unknown
        guard chargingGate.shouldOpen(power:power,enabled:chargingAuto,active:scenePhase == .active,
            home:activeModule==nil && !petHomeBusy,timerReady:model.state.phase == .ready) else{return}
        openChargingClock(automatic:true)
    }
    @MainActor private func openChargingClock(automatic:Bool){
        guard scenePhase == .active,activeModule==nil,canOpenChargingClock else{return}
        if automatic{guard chargingAuto,!petHomeBusy,model.state.phase == .ready else{return}}
        else{chargingGate.manuallyOpened()}
        chargingAutomatic=automatic
        activeModule=ModuleLaunchRequest(route:.chargingClock)
    }
    @MainActor private func openModule(_ requested:MobileRoute){
        if requested == .chargingClock{openChargingClock(automatic:false);return}
        let route=AssistantPreferences.destination(requested,visible:showAssistant)
        guard route.supported(on:.phone) else{return}
        if route == .timer {model.refresh()}
        activeModule=ModuleLaunchRequest(route:route)
    }
    @ViewBuilder private func moduleSheet(_ route:MobileRoute)->some View {
        switch route {
        case .chargingClock:ChargingClockView(automatic:chargingAutomatic){
            if activeModule?.route == .chargingClock{activeModule=nil}
        }
        case .health:HubHealthRoot()
        case .care:HubCareView()
        case .keyboard:KeyboardGuideView()
        case .bro:BroMobileView()
        case .calendar:GraphiteCalendarView(demo:false)
        case .reminders:GraphiteRemindersView(demo:false)
        case .pet:
            NavigationStack {
                HappyMacPlayground(openModule:{openModule($0)},chooseTimer:{kind in
                    guard HMPScenarioTimerPolicy.canSelect(model.state.phase) else{return false}
                    model.select(kind);return true
                }) { mood,replay,gaze in PlaygroundSprite(mood:mood,replay:replay,gazeIndex:gaze) }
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


// Keep the same destinations while adapting to larger text sizes.
private struct AccessibleModuleGrid<Content:View>:View {
    @Environment(\.dynamicTypeSize) private var size
    @ViewBuilder let content:()->Content
    var body:some View {
        LazyVGrid(columns:Array(repeating:GridItem(.flexible()),count:size.isAccessibilitySize ? 1:2),spacing:7,content:content)
    }
}
