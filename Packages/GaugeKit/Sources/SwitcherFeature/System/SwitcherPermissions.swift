import AppKit
import ApplicationServices
import Observation

/// The two permissions the switcher has to do with, as far as Settings shows them.
@MainActor
@Observable
final class SwitcherPermissions {
    /// Whether Gauge may see keys and other apps' windows, without which nothing works.
    private(set) var hasAccessibility = true
    /// Whether Gauge may take pictures of windows.
    private(set) var hasScreenRecording = true

    /// Looks again. Call it for as long as they can be seen: macOS doesn't tell of a change.
    func refresh() async {
        // Asking about Screen Recording takes about ten milliseconds, too long for the main thread.
        let (accessibility, recording) = await Task.detached {
            (AXIsProcessTrusted(), CGPreflightScreenCaptureAccess())
        }.value
        if hasAccessibility != accessibility { hasAccessibility = accessibility }
        if hasScreenRecording != recording { hasScreenRecording = recording }
    }

    /// Has macOS add Gauge to the list in System Settings, and shows that list.
    func askForAccessibility() {
        // kAXTrustedCheckOptionPrompt by its value: Swift 6 takes the variable for shared state.
        // Without the prompt, which would only offer what is opened here anyway.
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": false] as CFDictionary)
        open("Privacy_Accessibility")
    }

    func askForScreenRecording() {
        // Puts Gauge in the list, and asks the first time.
        CGRequestScreenCaptureAccess()
        open("Privacy_ScreenCapture")
    }

    private func open(_ list: String) {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?\(list)") else { return }
        NSWorkspace.shared.open(url)
    }
}
