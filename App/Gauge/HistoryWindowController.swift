import AppKit
import GaugeCore
import GaugeUI
import SwiftUI

/// Shows the history window: all recorded charts of one module, from 1 hour to 30 days. A graph's
/// range menu opens it.
///
/// There is one window. Opening another module's history shows that in it.
@MainActor
final class HistoryWindowController: NSObject, NSWindowDelegate {
    /// The window while it is open.
    private(set) var window: NSWindow?
    /// The module it shows.
    private(set) var featureID: FeatureID?
    private let present: @MainActor (NSWindow) -> Void

    /// - Parameter present: Brings the window to the front; tests pass one that doesn't.
    init(present: @escaping @MainActor (NSWindow) -> Void = HistoryWindowController.bringToFront) {
        self.present = present
    }

    /// Opens the window on `feature`'s charts, found in `source`, or changes the open one to them.
    func show(_ feature: any Feature, source: DropdownHistorySource) {
        let window = window ?? makeWindow()
        if featureID != feature.featureID {
            window.contentViewController = NSHostingController(
                rootView: HistoryWindowContent(feature: feature, source: source))
            window.title = HistoryWindowView.title(name: String(localized: type(of: feature).displayName))
            window.setContentSize(
                Self.size(chartCount: source.charts.count, visibleHeight: window.screen?.visibleFrame.height))
            window.contentMinSize = Self.minimumSize
            if self.window == nil { window.center() }
        }
        self.window = window
        featureID = feature.featureID
        present(window)
    }

    /// As drawn for one chart, and 200 pt more for each further one, as far as the screen allows.
    static func size(chartCount: Int, visibleHeight: CGFloat?) -> CGSize {
        let height = 330 + 200 * CGFloat(max(chartCount - 1, 0))
        return CGSize(width: 660, height: min(height, (visibleHeight ?? 800) - 80))
    }

    private static let minimumSize = CGSize(width: 520, height: 280)

    private func makeWindow() -> NSWindow {
        let window = NSWindow(
            contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered,
            defer: true)
        // The content draws the title beside the ranges. This one is for VoiceOver and Mission Control.
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        return window
    }

    private static func bringToFront(_ window: NSWindow) {
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        // An app without a Dock icon isn't always given the front; show the window anyway.
        window.orderFrontRegardless()
    }

    func windowWillClose(_ notification: Notification) {
        window?.delegate = nil
        window?.contentViewController = nil
        window = nil
        featureID = nil
    }
}

/// The window's content, in the colours the user gave the module's dropdown.
private struct HistoryWindowContent: View {
    let feature: any Feature
    let source: DropdownHistorySource

    var body: some View {
        @Bindable var selection = source.selection
        HistoryWindowView(
            name: String(localized: type(of: feature).displayName), charts: source.charts,
            range: $selection.windowRange, load: source.load, openSettings: source.openSettings
        )
        .environment(\.dropdownPalette, feature.dropdownCustomization?.palette ?? DropdownPalette())
    }
}
