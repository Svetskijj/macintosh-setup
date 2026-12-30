import SwiftUI
#if os(macOS)
import CoreText
#endif

@main struct MacintoshFocusApp:App{
    @StateObject private var store=FocusStore()
    init(){
        #if os(macOS)
        // Process-local registration of the bundled original font, not a system change.
        if let font=Bundle.main.url(forResource:"GraphitePixelDisplay-Regular",withExtension:"ttf"){
            CTFontManagerRegisterFontsForURL(font as CFURL,.process,nil)
        }
        #endif
    }
    var body:some Scene{
        WindowGroup{FocusRoot(store:store)}
    }
}
