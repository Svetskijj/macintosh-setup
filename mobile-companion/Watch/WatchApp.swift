import SwiftUI

@main struct MacintoshWatch: App {
    @StateObject private var model = TimerModel()
    @State private var controlsVisible=false
    @State private var toolboxVisible=false
    @State private var toolboxPage:ToolPage = .calc
    @State private var toolboxNavigationToken=UUID()
    @State private var settingsVisible=false
    @State private var playgroundVisible=false
    @State private var calendarVisible=false
    @State private var remindersVisible=false
    @State private var broVisible=false
    @AppStorage("mobileContrast") private var highContrast=false
    var body: some Scene {
        WindowGroup {
            ScrollView {
                Button {toolboxPage = .clock;toolboxNavigationToken=UUID();toolboxVisible=true} label:{
                    GraphiteLiveClock(compact:true,showSettings:false)
                }.buttonStyle(.plain).accessibilityHint("Открыть Macintosh Clock")
                MobilePetScreen(model:model,controlsVisible:$controlsVisible)
                    .preferredColorScheme(.dark)
                Button {toolboxPage = .calc;toolboxNavigationToken=UUID();toolboxVisible=true} label:{Label("Инструменты",systemImage:"wrench.and.screwdriver").font(.caption2)}
                    .accessibilityLabel("Открыть инструменты")
                Button {settingsVisible=true} label:{Label("Настройки",systemImage:"gearshape").font(.caption2)}
                Button {playgroundVisible=true} label:{Label("Игры",systemImage:"gamecontroller").font(.caption2)}
                Button {calendarVisible=true} label:{Label("Календарь",systemImage:"calendar").font(.caption2)}
                Button {broVisible=true} label:{Label("Bro",systemImage:"bubble.left.and.bubble.right").font(.caption2)}
                Button {remindersVisible=true} label:{Label("Напоминания",systemImage:"checklist").font(.caption2)}
            }
            .background(highContrast ? Color.black : Color(red:0.075,green:0.08,blue:0.09))
            .sheet(isPresented:$broVisible){BroMobileView()}
            .sheet(isPresented:$calendarVisible){GraphiteCalendarView(demo:false)}
            .sheet(isPresented:$remindersVisible){GraphiteRemindersView(demo:false)}
            .sheet(isPresented:$playgroundVisible){
                HappyMacPlayground { mood in PlaygroundSprite(mood:mood) }
            }
            .sheet(isPresented:$settingsVisible){CompanionSettingsView(model:model)}
            .onOpenURL { url in
                switch MobileRoute.parse(url,expectedScheme:"macintoshwatch") {
                case .timer: toolboxVisible=false;controlsVisible=true;model.refresh()
                case .toolbox: toolboxPage = .calc;toolboxNavigationToken=UUID();toolboxVisible=true
                case .clock: calendarVisible=false; playgroundVisible=false;controlsVisible=false;toolboxPage = .clock;toolboxNavigationToken=UUID();toolboxVisible=true
                case .calendar: toolboxVisible=false; playgroundVisible=false; controlsVisible=false; calendarVisible=true
                case .pet: toolboxVisible=false; calendarVisible=false; controlsVisible=false; playgroundVisible=true
                case nil:break
                }
            }
            .sheet(isPresented:$toolboxVisible) {
                EmbeddedToolboxView(initialPage:toolboxPage).id(toolboxNavigationToken)
            }
        }
    }
}
