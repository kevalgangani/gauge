import AppKit
import SwiftUI

/// Makes Settings, the app's only window, behave like a normal app window although
/// Gauge is a menu-bar-only (`LSUIElement`) app.
///
/// An accessory app is never frontmost by itself, so a newly opened Settings window can
/// land behind other apps and has no Dock icon or app switcher entry to get it back.
/// While Settings is open the app becomes a regular app (`.regular` activation policy)
/// and is activated; when the window closes, `SettingsWindowTracker` switches it back
/// to `.accessory`. Only first-party AppKit and SwiftUI API is used.
@MainActor
enum SettingsActivation {
    /// Opens Settings in front of other apps, using SwiftUI's `openSettings` action.
    static func open(with openSettings: OpenSettingsAction) {
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        openSettings()
    }
}

/// Opens Settings from AppKit code (menus, the app delegate), which has no SwiftUI
/// environment and so no `openSettings` action of its own.
///
/// `request()` bumps a counter; `SettingsOpenerView`, hosted in the menu bar, observes
/// it and calls its environment's `openSettings`. Only first-party API is used.
@MainActor
@Observable
final class SettingsOpener {
    /// How many times Settings has been requested; the view reacts to each change.
    private(set) var requests = 0

    /// Asks the hosted `SettingsOpenerView` to open Settings.
    func request() {
        requests += 1
    }
}

/// An invisible view that owns `@Environment(\.openSettings)` on behalf of AppKit
/// callers. It must stay in a live window, so `StatusBarController` keeps it inside a
/// status item button.
struct SettingsOpenerView: View {
    let opener: SettingsOpener

    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .accessibilityHidden(true)
            .onChange(of: opener.requests) {
                SettingsActivation.open(with: openSettings)
            }
    }
}

/// Placed in the Settings view hierarchy: brings its window to the front when it is
/// shown and returns the app to `.accessory` when it closes.
struct SettingsWindowTracker: NSViewRepresentable {
    let sizer: SettingsWindowSizer

    func makeNSView(context: Context) -> SettingsWindowTrackerView { SettingsWindowTrackerView(sizer: sizer) }

    func updateNSView(_ nsView: SettingsWindowTrackerView, context: Context) {}
}

/// The AppKit side of `SettingsWindowTracker`.
final class SettingsWindowTrackerView: NSView {
    private let sizer: SettingsWindowSizer
    private var closeObserver: (any NSObjectProtocol)?
    private var styleObservation: NSKeyValueObservation?

    init(sizer: SettingsWindowSizer) {
        self.sizer = sizer
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    /// Keeps the window resizable. Its content sets the limits (as wide as it opens, no
    /// shorter, as tall as the screen allows), but SwiftUI takes `.resizable` off a
    /// `Settings` scene's window after configuring it, so it is put back whenever it goes.
    private func keepResizable(_ window: NSWindow) {
        window.styleMask.insert(.resizable)
        styleObservation = window.observe(\.styleMask) { window, _ in
            MainActor.assumeIsolated {
                if !window.styleMask.contains(.resizable) { window.styleMask.insert(.resizable) }
            }
        }
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        stopObserving()
        sizer.follow(window)
        guard let window else { return }
        // The toolbar strip with the page's name and the window buttons inside the sidebar, as in
        // System Settings. `SettingsView` puts the toolbar itself there.
        window.toolbarStyle = .unified
        keepResizable(window)
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        closeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: window, queue: .main
        ) { _ in
            MainActor.assumeIsolated { _ = NSApp.setActivationPolicy(.accessory) }
        }
    }

    /// Invisible and never the target of a click.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    isolated deinit {
        stopObserving()
    }

    private func stopObserving() {
        if let closeObserver {
            NotificationCenter.default.removeObserver(closeObserver)
        }
        closeObserver = nil
        styleObservation = nil
    }
}
