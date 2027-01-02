import AppKit
import GaugeUI

/// What the Settings pages ask the Mac beside what ``Mac`` knows. Tests answer themselves.
@MainActor
struct PageDesktop {
    /// Whether this macOS has a permission for reading what other apps copy.
    var hasPastePermission = if #available(macOS 15.4, *) { true } else { false }
    /// Has macOS add Gauge to the list of apps that may press keys, and shows that list.
    var openAccessibility: () -> Void = {
        // kAXTrustedCheckOptionPrompt by its value: Swift 6 takes the variable for shared state.
        // Without the prompt, which would only offer what is opened here anyway.
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": false] as CFDictionary)
        SystemSettingsPage.accessibility.open()
    }
    /// Asks the user for apps, and gives where they are.
    var chooseApps: () -> [URL] = { AppPicker.choose(allowsSeveral: true) }
    /// Knows the names and icons of apps.
    var applications: any ApplicationResolving = WorkspaceApplications()
}
