import AppKit
import SwiftUI

/// Opens Settings so that it behaves like a normal app window although Gauge is a
/// menu-bar-only (`LSUIElement`) app: Gauge becomes a regular app (``DockPresence``) and is
/// activated first, and `SettingsWindowTracker` takes over once the window exists. Only
/// first-party AppKit and SwiftUI API is used.
@MainActor
enum SettingsActivation {
    /// Opens Settings in front of other apps, using SwiftUI's `openSettings` action.
    static func open(with openSettings: OpenSettingsAction) {
        DockPresence.shared.prepareForWindow()
        DockPresence.activateApp()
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

/// Placed in the Settings view hierarchy: shows its window through ``DockPresence``, which
/// brings it to the front and returns the app to `.accessory` once no window is open.
struct SettingsWindowTracker: NSViewRepresentable {
    let sizer: SettingsWindowSizer
    let content: SettingsWindowContent
    /// What the sidebar's names need now.
    let sidebarWidth: CGFloat

    func makeNSView(context: Context) -> SettingsWindowTrackerView {
        SettingsWindowTrackerView(sizer: sizer, content: content)
    }

    func updateNSView(_ nsView: SettingsWindowTrackerView, context: Context) {
        nsView.sidebarWidth = sidebarWidth
        nsView.isContentHeld = content.isHeld
    }
}

/// The AppKit side of `SettingsWindowTracker`.
final class SettingsWindowTrackerView: NSView {
    private let sizer: SettingsWindowSizer
    private let content: SettingsWindowContent
    private var styleObservation: NSKeyValueObservation?
    var sidebarWidth = SettingsSidebarWidth.standard {
        didSet { holdSidebar() }
    }

    /// The sidebar is a new one each time the window gets its views back.
    var isContentHeld = true {
        didSet { if isContentHeld, !oldValue { holdSidebar() } }
    }

    init(sizer: SettingsWindowSizer, content: SettingsWindowContent) {
        self.sizer = sizer
        self.content = content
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
        styleObservation = nil
        sizer.follow(window)
        content.follow(window)
        guard let window else { return }
        // The toolbar strip with the page's name and the window buttons inside the sidebar, as in
        // System Settings. `SettingsView` puts the toolbar itself there.
        window.toolbarStyle = .unified
        keepResizable(window)
        DockPresence.shared.show(window)
        holdSidebar()
    }

    /// Once the views are laid out, which is after the split view has restored its saved width.
    private func holdSidebar() {
        DispatchQueue.main.async { [weak self] in
            guard let self, let content = window?.contentView else { return }
            SettingsSidebarWidth.hold(sidebarWidth, in: content)
        }
    }

    /// Invisible and never the target of a click.
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}
