import AppKit
import GaugeCore
import SwiftUI
import os

/// A command of a dropdown: a row below the sections, like an `NSMenuItem`, or the button at the
/// left of the title bar.
///
/// Features return these from ``Feature/menuItems``; the app appends its own
/// "Gauge Settings" item and renders each one with ``MenuItemRow``.
public struct DropdownMenuItem: Identifiable, Sendable {
    /// Stable identifier, unique within one dropdown.
    public let id: String
    /// The item's title; end it with "…" when the action opens another window or app.
    public let title: LocalizedStringResource
    /// The symbol of the button in the ``DropdownHeader``.
    public let symbolName: String
    /// The keyboard shortcut shown on the right and bound while the dropdown is open.
    public let shortcut: KeyboardShortcut?
    /// What clicking the item does. The dropdown closes afterwards.
    public let action: @MainActor () -> Void

    /// The symbol of a command that names none: an arrow leading to another app.
    public static let defaultSymbolName = "arrow.up.forward.app"

    /// Creates a menu item.
    public init(
        id: String, title: LocalizedStringResource, symbolName: String = defaultSymbolName,
        shortcut: KeyboardShortcut? = nil, action: @escaping @MainActor () -> Void
    ) {
        self.id = id
        self.title = title
        self.symbolName = symbolName
        self.shortcut = shortcut
        self.action = action
    }

    /// Bundle identifier of the app ``openActivityMonitor`` opens.
    public static let activityMonitorBundleID = "com.apple.ActivityMonitor"

    /// "Open Activity Monitor", the command of the modules that measure the Mac's work.
    public static var openActivityMonitor: DropdownMenuItem {
        openApplication(
            id: "activityMonitor", title: LocalizedStringResource("Open Activity Monitor", bundle: .gaugeUI),
            symbolName: "chart.bar", bundleIdentifier: activityMonitorBundleID)
    }

    /// An item that launches the app with `bundleIdentifier`, or brings it to the front if
    /// it is running, such as "Open Activity Monitor". Logs when the app is missing or
    /// fails to open.
    public static func openApplication(
        id: String, title: LocalizedStringResource, symbolName: String = defaultSymbolName, bundleIdentifier: String
    ) -> DropdownMenuItem {
        DropdownMenuItem(id: id, title: title, symbolName: symbolName) {
            ApplicationOpener.open(bundleIdentifier: bundleIdentifier)
        }
    }
}

/// Opens apps for ``DropdownMenuItem/openApplication(id:title:bundleIdentifier:)``.
@MainActor
enum ApplicationOpener {
    private nonisolated static let logger = Log.logger(category: "ui")

    /// Opens the app with `bundleIdentifier`. Returns false, after passing a message to
    /// `report`, when no such app is installed; a later launch failure is reported too.
    @discardableResult
    static func open(
        bundleIdentifier: String,
        report: @escaping @Sendable (String) -> Void = { logger.error("\($0, privacy: .public)") }
    ) -> Bool {
        let workspace = NSWorkspace.shared
        guard let url = workspace.urlForApplication(withBundleIdentifier: bundleIdentifier) else {
            report("App not found: \(bundleIdentifier)")
            return false
        }
        workspace.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if let error {
                report("Couldn't open \(bundleIdentifier): \(String(describing: error))")
            }
        }
        return true
    }
}
