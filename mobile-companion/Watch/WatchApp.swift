import SwiftUI

@main struct MacintoshWatch: App {
    @StateObject private var model = TimerModel()
    @State private var controlsVisible=false
    var body: some Scene {
        WindowGroup {
            ScrollView {
                MobilePetScreen(model:model,controlsVisible:$controlsVisible)
                    .preferredColorScheme(.dark)
            }
            .onOpenURL { _ in controlsVisible=true; model.refresh() }
        }
    }
}
