import Foundation
import GaugeUI

/// The icon in the menu bar.
extension Clipboard: MenuBarTool {
    /// Whether the icon is there while the tool is on.
    public var isInMenuBar: Bool {
        get { settings.showsInMenuBar }
        set { settings.showsInMenuBar = newValue }
    }

    /// Its place in the menu bar order.
    public var menuBarID: String { "tool.clipboard" }

    /// The tool's icon in Settings too.
    public var menuBarSymbolName: String { "clipboard" }

    /// The icon's name.
    public var menuBarTitle: LocalizedStringResource { LocalizedStringResource("Clipboard", bundle: .clipboardFeature) }

    /// Dimmed while nothing is saved: because the user paused that, or because macOS doesn't allow it.
    public var isMenuBarDimmed: Bool {
        switch recorder?.status {
        case .paused, .needsAccess: true
        case .off, .saving, .cannotSave, nil: false
        }
    }

    /// Opens the history, or closes it. The menu then opens on a right click.
    public var primaryAction: (@MainActor () -> Void)? {
        guard let panel else { return nil }
        return { panel.iconClicked() }
    }

    /// The menu's lines. The app adds the one that opens Settings.
    public var menu: [ToolMenuEntry] {
        guard let recorder, let panel else { return [] }
        let title =
            recorder.isPaused
            ? String(localized: "Resume Saving", bundle: .module) : String(localized: "Pause Saving", bundle: .module)
        return [
            .action(title: String(localized: "Show History", bundle: .module), shortcutID: Self.showID) {
                panel.toggle()
            },
            .action(title: title) { recorder.isPaused.toggle() },
        ]
    }
}
