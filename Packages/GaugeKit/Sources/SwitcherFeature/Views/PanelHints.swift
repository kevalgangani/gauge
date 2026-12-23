import Foundation

/// The shortcuts named below the row of icons.
enum PanelHints {
    /// With macOS's usual keys.
    @MainActor static var standard: [PanelModel.Hint] {
        hints(for: ShortcutTable([.windows: ShortcutSlot.windows.standard]))
    }

    /// Those that apply with the shortcuts in `table`.
    @MainActor static func hints(for table: ShortcutTable) -> [PanelModel.Hint] {
        var hints: [PanelModel.Hint] = []
        if let windows = table.shortcuts[.windows] {
            // The modifiers are down already, so only the key is left to press.
            let key = SwitcherShortcut(keyCode: windows.keyCode, modifiers: []).displayText
            hints.append(.init(keys: key, action: LocalizedStringResource("Next window", bundle: .switcherFeature)))
        }
        hints.append(.init(keys: "W", action: LocalizedStringResource("Close", bundle: .switcherFeature)))
        hints.append(.init(keys: "Q", action: LocalizedStringResource("Quit", bundle: .switcherFeature)))
        hints.append(.init(keys: "esc", action: LocalizedStringResource("Cancel", bundle: .switcherFeature)))
        return hints
    }
}
