import SwiftUI
#if os(macOS)
import Sparkle
#endif

/// Lets views outside the App struct ask the one Sparkle updater to check.
enum Updates {
    static var check: () -> Void = {}
}

@main struct MyApp: App {
    #if os(macOS)
    @NSApplicationDelegateAdaptor private var appDelegate: AppDelegate
    private let updaterController = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)

    init() {
        Updates.check = { [updaterController] in updaterController.updater.checkForUpdates() }
    }

    var body: some Scene {
        // The HUD window and menu bar item are created by AppDelegate.
        // A scene is still required, and this one shows nothing on launch.
        Settings {
            EmptyView()
        }
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { updaterController.updater.checkForUpdates() }
            }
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
