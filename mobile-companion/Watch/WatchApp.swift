import SwiftUI

@main struct MacintoshWatch: App {
    @StateObject private var model = TimerModel()
    @StateObject private var moduleRouter=ModuleLaunchRouter.shared
    @State private var activeModule:ModuleLaunchRequest?
    @State private var showModules=false
    @AppStorage("mobileContrast") private var highContrast=false
    @AppStorage("home-modules-visible-v1") private var homeModules=true
    var body: some Scene {
        WindowGroup {
            ScrollView {
                VStack(spacing:8) {
                    MobilePetScreen(model:model,foregroundVisible:activeModule==nil,
                        openGames:{openModule(.pet)},openTimer:{openModule(.timer)},openClock:{openModule(.clock)})
                    if homeModules {
                    Button{showModules.toggle()}label:{HStack{Text("Модули");Spacer();Image(systemName:showModules ? "chevron.up":"chevron.down")}}.font(.caption)
                    if showModules {
                        VStack(spacing:4){
                        Button {openModule(.toolbox)} label:{Label("Инструменты",systemImage:"wrench.and.screwdriver").font(.caption2)}
                        Button {openModule(.calendar)} label:{Label("Календарь",systemImage:"calendar").font(.caption2)}
                        Button {openModule(.reminders)} label:{Label("Напоминания",systemImage:"checklist").font(.caption2)}
                        Button {openModule(.bro)} label:{Label("Бро",systemImage:"bubble.left.and.bubble.right").font(.caption2)}
                        }
                    }
                    }
                    Button {openModule(.settings)} label:{Label("Настройки",systemImage:"gearshape").font(.caption2)}
                }
            }.preferredColorScheme(.dark)
            .background(highContrast ? Color.black : Color(red:0.075,green:0.08,blue:0.09))
            .onOpenURL { url in
                if let route=MobileRoute.parse(url,expectedScheme:"macintoshwatch"){openModule(route)}
            }
            .onChange(of:moduleRouter.pending,initial:true){_,ticket in
                if let ticket{Task{@MainActor in
                    if let route=moduleRouter.consume(ticket){openModule(route)}
                }}
            }
            .sheet(item:$activeModule){request in moduleSheet(request.route).id(request.id)}
        }
    }
    @MainActor private func openModule(_ route:MobileRoute){
        guard route.supported(on:.watch) else{return}
        if route == .timer{model.refresh()}
        activeModule=ModuleLaunchRequest(route:route)
    }
    @ViewBuilder private func moduleSheet(_ route:MobileRoute)->some View {
        switch route {
        case .bro:BroMobileView()
        case .calendar:GraphiteCalendarView(demo:false)
        case .reminders:GraphiteRemindersView(demo:false)
        case .pet:HappyMacPlayground(openModule:{openModule($0)},chooseTimer:{kind in
                    guard HMPScenarioTimerPolicy.canSelect(model.state.phase) else{return false}
                    model.select(kind);return true
                }) {mood,replay in PlaygroundSprite(mood:mood,replay:replay)}
        case .settings:CompanionSettingsView(model:model)
        case .toolbox,.clock:EmbeddedToolboxView(initialPage:route == .clock ? .clock:.calc).id(route)
        case .timer:
            ScrollView{TimerView(model:model)}.navigationTitle("Таймер")
        case .camera,.video,.photos,.notes,.keyboard:EmptyView()
        }
    }
}
