import SwiftUI

@main struct MyApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate

    var body: some Scene {
        // The HUD window and menu bar item are created by AppDelegate.
        // A scene is still required, and this one shows nothing on launch.
        Settings {
            EmptyView()
        }
    }
    #else
    var body: some Scene {
        WindowGroup {
            Text("PulseHUD is a macOS app.")
        }
    }
    #endif
}
