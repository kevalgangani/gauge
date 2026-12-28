import AppKit
import KeyboardShortcuts

extension Hotkey {
    /// Shows the keys next to `item` in its menu, where they also choose it.
    @MainActor public func show(in item: NSMenuItem) {
        item.setShortcut(shortcut)
    }
}
