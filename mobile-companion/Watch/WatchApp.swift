import SwiftUI

@main struct MacintoshWatch: App {
    @StateObject private var model = TimerModel()
    @State private var controlsVisible=false
    @State private var toolboxVisible=false
    var body: some Scene {
        WindowGroup {
            ScrollView {
                MobilePetScreen(model:model,controlsVisible:$controlsVisible)
                    .preferredColorScheme(.dark)
                Button {toolboxVisible=true} label:{Label("Инструменты",systemImage:"wrench.and.screwdriver").font(.caption2)}
                    .accessibilityLabel("Открыть инструменты")
            }
            .onOpenURL { url in
                switch MobileRoute.parse(url,expectedScheme:"macintoshwatch") {
                case .timer: toolboxVisible=false;controlsVisible=true;model.refresh()
                case .toolbox: toolboxVisible=true
                case nil:break
                }
            }
            .sheet(isPresented:$toolboxVisible) {
                EmbeddedToolboxView()
            }
        }
    }
}
