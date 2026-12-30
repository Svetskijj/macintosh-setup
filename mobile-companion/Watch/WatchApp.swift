import SwiftUI

@main struct MacintoshWatch: App {
    @StateObject private var model = TimerModel()
    var body: some Scene {
        WindowGroup {
            ScrollView {
                DeviceStatusStrip()
                TimerView(model: model)
                    .preferredColorScheme(.dark)
            }
            .onOpenURL { _ in model.refresh() }
        }
    }
}
