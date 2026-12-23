import AppKit
import Observation
import SwiftUI

/// Shows the Welcome window: once on first launch, and again from Settings → General.
///
/// The window is a plain titled window that macOS draws: a transparent title bar with no
/// title, the close button only (minimise and zoom are dimmed), not resizable, sized to its
/// content and centred. Closing it with the red button is the same as Continue.
///
/// Gauge has no Dock icon, so the window is brought in front of other apps when it opens.
/// `@Observable` only so SwiftUI views can take it from the environment.
@MainActor
@Observable
final class WelcomeWindowController: NSObject, NSWindowDelegate {
    @ObservationIgnored private let makeModel: @MainActor () -> WelcomeModel
    @ObservationIgnored private var window: NSWindow?
    @ObservationIgnored private var model: WelcomeModel?

    /// - Parameter makeModel: creates the state for one showing, read from the current settings.
    init(makeModel: @escaping @MainActor () -> WelcomeModel) {
        self.makeModel = makeModel
    }

    /// Whether the window is open.
    var isShowing: Bool { window != nil }

    /// Opens the window in front of other apps, or brings it forward if it is already open.
    func show() {
        let window = window ?? makeWindow()
        self.window = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        // An app without a Dock icon isn't always given the front; show the window anyway.
        window.orderFrontRegardless()
    }

    func makeWindow() -> NSWindow {
        let model = makeModel()
        self.model = model
        model.start()
        let content = NSHostingController(
            rootView: WelcomeView(model: model) { [weak self] in self?.finishAndClose() })
        // The window follows the content's height, for example when the footnote appears.
        content.sizingOptions = [.preferredContentSize]
        let window = NSWindow(contentViewController: content)
        window.styleMask = [.titled, .closable]
        // Read by VoiceOver and Mission Control; not drawn.
        window.title = String(localized: "Welcome to Gauge")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.layoutIfNeeded()
        window.center()
        return window
    }

    /// Continue: saves the choices and closes, or stays open if Launch at Login failed.
    private func finishAndClose() {
        guard model?.finish() ?? true else { return }
        window?.close()
    }

    /// The red button (and ⌘W) is Continue with the current choices.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        model?.finish() ?? true
    }

    func windowWillClose(_ notification: Notification) {
        window?.delegate = nil
        model?.stop()
        window = nil
        model = nil
    }
}
