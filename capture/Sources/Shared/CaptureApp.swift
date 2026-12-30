import SwiftUI
@main struct MacintoshCaptureApp:App {
    var body:some Scene { WindowGroup("Macintosh Capture"){CaptureHome()
        #if os(macOS)
        .frame(minWidth:420,minHeight:560)
        #endif
    }}
}
