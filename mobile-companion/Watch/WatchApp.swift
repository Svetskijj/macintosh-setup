import SwiftUI

@main struct MacintoshWatch: App {
    @StateObject private var model = TimerModel()
    @Environment(\.scenePhase) private var scenePhase
    @StateObject private var moduleRouter=ModuleLaunchRouter.shared
    @State private var activeModule:ModuleLaunchRequest?
    @StateObject private var chargingStatus=DeviceStatusModel()
    @State private var chargingGate=ChargingClockGate()
    @State private var petHomeBusy=false
    @State private var chargingAutomatic=false
    @AppStorage("charging-clock-auto-v1") private var chargingAuto=false
    private var chargingObservationActive:Bool{chargingAuto && activeModule==nil && scenePhase == .active}
    private var canOpenChargingClock:Bool{model.state.phase != .running && model.state.phase != .paused}
    @State private var showModules=false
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
    var body: some Scene {
        WindowGroup {
            ScrollView {
                VStack(spacing:8) {
                    MobilePetScreen(model:model,foregroundVisible:activeModule==nil,homeInteractionBusy:$petHomeBusy,
                        openGames:{openModule(.pet)},openTimer:{openModule(.timer)},openClock:{openModule(.clock)})
                    Button {openModule(.health)} label:{
                        Label("Здоровье",systemImage:"heart.text.square").font(.caption).frame(maxWidth:.infinity,minHeight:44)
                    }.buttonStyle(.bordered).accessibilityLabel("Здоровье")
                    VStack(alignment:.leading,spacing:4){
                        Text("Устройство").font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary).accessibilityAddTraits(.isHeader)
                        Button {openModule(.care)} label:{
                            Label("Система",systemImage:"gauge").font(.caption).frame(maxWidth:.infinity,minHeight:44)
                        }.buttonStyle(.bordered).accessibilityLabel("Система")
                        Button {openModule(.settings)} label:{
                            Label("Настройки",systemImage:"gearshape").font(.caption2).frame(maxWidth:.infinity,minHeight:44)
                        }.buttonStyle(.bordered).accessibilityLabel("Настройки")
                        Button{openModule(.chargingClock)}label:{
                            Label("Часы на зарядке",systemImage:"clock").font(.headline)
                                .frame(maxWidth:.infinity,minHeight:44)
                        }.buttonStyle(.bordered).accessibilityLabel("Часы на зарядке")
                         .disabled(!canOpenChargingClock)
                         .accessibilityHint(canOpenChargingClock ? "Экран часов в приложении":"Сначала завершите активный таймер")
                        Toggle("Авто при зарядке",isOn:Binding(get:{chargingAuto},set:{enabled in
                            if enabled && !chargingAuto{chargingGate.explicitlyEnabled()}
                            chargingAuto=enabled
                        })).font(.body)
                            .frame(minHeight:44).accessibilityHint("Только на главной, когда таймер не работает")
                    }.accessibilityElement(children:.contain)
                    if homeModules {
                    Button{showModules.toggle()}label:{HStack{Text("Все модули");Spacer();Image(systemName:showModules ? "chevron.up":"chevron.down")}.frame(minHeight:44)}.font(.caption)
                        .accessibilityValue(showModules ? "Развёрнуто":"Свёрнуто")
                    if showModules {
                        VStack(spacing:4){
                        Button {openModule(.notes)} label:{Label("Заметки",systemImage:"note.text").font(.caption2).frame(minHeight:44)}
                        Button {openModule(.toolbox)} label:{Label("Инструменты",systemImage:"wrench.and.screwdriver").font(.caption2).frame(minHeight:44)}
                        Button {openModule(.calendar)} label:{Label("Календарь",systemImage:"calendar").font(.caption2).frame(minHeight:44)}
                        Button {openModule(.reminders)} label:{Label("Напоминания",systemImage:"checklist").font(.caption2).frame(minHeight:44)}
                        if showAssistant {Button {openModule(.bro)} label:{Label(AssistantPreferences.displayName(assistantName),systemImage:"bubble.left.and.bubble.right").font(.caption2).frame(minHeight:44)}}
                        }
                    }
                    }
                }
            }.preferredColorScheme(.dark)
            .background(highContrast ? Color.black : Color(red:0.075,green:0.08,blue:0.09))
            .onOpenURL { url in
                if activeModule==nil,let route=MobileRoute.parse(url,expectedScheme:"macintoshwatch"){openModule(route)}
            }
            .onChange(of:moduleRouter.pending,initial:true){_,ticket in
                if let ticket{Task{@MainActor in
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
            .sheet(item:$activeModule){request in moduleSheet(request.route).id(request.id)}
        }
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
        guard route.supported(on:.watch) else{return}
        if route == .timer{model.refresh()}
        activeModule=ModuleLaunchRequest(route:route)
    }
    @ViewBuilder private func moduleSheet(_ route:MobileRoute)->some View {
        switch route {
        case .chargingClock:ChargingClockView(automatic:chargingAutomatic){
            if activeModule?.route == .chargingClock{activeModule=nil}
        }
        case .health:HubHealthRoot()
        case .care:HubCareView()
        case .bro:BroMobileView()
        case .calendar:GraphiteCalendarView(demo:false)
        case .reminders:GraphiteRemindersView(demo:false)
        case .pet:HappyMacPlayground(openModule:{openModule($0)},chooseTimer:{kind in
                    guard HMPScenarioTimerPolicy.canSelect(model.state.phase) else{return false}
                    model.select(kind);return true
                }) {mood,replay,gaze in PlaygroundSprite(mood:mood,replay:replay,gazeIndex:gaze)}
        case .settings:CompanionSettingsView(model:model)
        case .toolbox,.clock,.notes:EmbeddedToolboxView(initialPage:route == .clock ? .clock:route == .notes ? .notes:.calc).id(route)
        case .timer:
            ScrollView{TimerView(model:model)}.navigationTitle("Таймер")
        case .camera,.video,.photos,.keyboard:EmptyView()
        }
    }
}
