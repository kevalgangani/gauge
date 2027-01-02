import GaugeFeatures
import SwiftUI

/// Where the program starts.
@main
enum Program {
    static func main() {
        // Copy Text and Clipboard start the program a second time, for one picture and nothing else.
        FeatureRegistry.helpIfAsked()
        GaugeApp.main()
    }
}

/// The Gauge menu bar app. It has no main window: status items are managed by
/// `StatusBarController` and the only scene is the standard Settings window. The Welcome
/// window is an AppKit window (`WelcomeWindowController`).
struct GaugeApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            SettingsView(
                model: appDelegate.settingsModel, appSwitcher: appDelegate.appSwitcher, copyText: appDelegate.copyText,
                clipboard: appDelegate.clipboard
            )
            .environment(appDelegate.updatesModel)
            .environment(appDelegate.welcome)
            .environment(appDelegate.dropdownHotkeys)
            .environment(\.warningStates, appDelegate.warnings)
            .environment(appDelegate.alertPermission)
        }
        // The window's limits come from SettingsView: its fixed width, like System Settings,
        // and a minimum height. SettingsWindowTracker keeps it resizable within them.
        .windowResizability(.contentSize)
        .windowToolbarStyle(.unified)
    }
}
