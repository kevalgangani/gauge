import AppKit
import GaugeCore
import GaugeUI
import SwiftUI

// MARK: - Spacers

extension StatusBarController {
    /// Adds a blank status item for the spacer `id`: fixed width, no dropdown.
    func createSpacer(_ id: String) {
        let statusItem = NSStatusBar.system.statusItem(withLength: settings.spacerWidth(id: id).points)
        if let button = statusItem.button {
            button.setAccessibilityLabel(String(localized: "Spacer"))
            // Clicking it does nothing, and shows nothing.
            (button.cell as? NSButtonCell)?.highlightsBy = []
        }
        spacers[id] = statusItem
        logCreation(id)
    }

    /// Adds `id` to ``creationLog``, keeping only the latest ``creationLogLimit``.
    func logCreation(_ id: String) {
        creationLog = Array((creationLog + [id]).suffix(Self.creationLogLimit))
    }

    /// The spacer status item with `id`, while it is shown; for tests.
    func spacerItem(id: String) -> NSStatusItem? {
        spacers[id]
    }
}
