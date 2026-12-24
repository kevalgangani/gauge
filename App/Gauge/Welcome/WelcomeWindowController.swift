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

    @ObservationIgnored private let bringToFront: @MainActor (NSWindow) -> Void

    /// - Parameters:
    ///   - makeModel: creates the state for one showing, read from the current settings.
    ///   - bringToFront: puts the window in front of other apps; tests don't.
    init(
        makeModel: @escaping @MainActor () -> WelcomeModel,
        bringToFront: @escaping @MainActor (NSWindow) -> Void = DockPresence.activateAndOrderFront
    ) {
        self.makeModel = makeModel
        self.bringToFront = bringToFront
    }

    /// Whether the window is open.
    var isShowing: Bool { window != nil }

    /// Opens the window in front of other apps, or brings it forward if it is already open.
    func show() {
        bringToFront(window ?? makeWindow())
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
        self.window = window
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
