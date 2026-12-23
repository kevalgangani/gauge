import Foundation

/// The shortcuts in use, and which one a key press is.
struct ShortcutTable: Equatable, Sendable {
    /// Those in use, in the order they are tried: were two stored with the same keys, the first
    /// would win.
    private(set) var shortcuts: [ShortcutSlot: SwitcherShortcut]
    /// The keys that type ` on the current keyboard, which count for ⌘`.
    var backtickKeys: Set<UInt16>

    init(_ shortcuts: [ShortcutSlot: SwitcherShortcut], backtickKeys: Set<UInt16> = []) {
        self.shortcuts = shortcuts
        self.backtickKeys = backtickKeys
    }

    /// A shortcut found for a key press.
    struct Match: Equatable, Sendable {
        let slot: ShortcutSlot
        /// Whether ⇧ was added, which starts from the other end of the list.
        let isBackwards: Bool
    }

    /// The shortcut `keyCode` with exactly `modifiers` is, or is with ⇧ added. A shortcut that
    /// has those very keys comes before one that would need ⇧ to be left out.
    func match(keyCode: UInt16, modifiers: KeyModifiers) -> Match? {
        if let slot = slot(keyCode: keyCode, modifiers: modifiers) { return Match(slot: slot, isBackwards: false) }
        guard modifiers.contains(.shift) else { return nil }
        return slot(keyCode: keyCode, modifiers: modifiers.subtracting(.shift)).map {
            Match(slot: $0, isBackwards: true)
        }
    }

    /// Whether `keyCode` is the key of `slot`, whatever modifiers are down.
    func isKey(_ keyCode: UInt16, of slot: ShortcutSlot) -> Bool {
        guard let shortcut = shortcuts[slot] else { return false }
        if shortcut.keyCode == keyCode { return true }
        return slot == .windows && shortcut == ShortcutSlot.windows.standard && backtickKeys.contains(keyCode)
    }

    /// Whether ⇧ held with the key of `slot` means backwards. Not when the shortcut itself has ⇧.
    func isBackwards(_ slot: ShortcutSlot, modifiers: KeyModifiers) -> Bool {
        modifiers.contains(.shift) && shortcuts[slot]?.modifiers.contains(.shift) != true
    }

    private func slot(keyCode: UInt16, modifiers: KeyModifiers) -> ShortcutSlot? {
        ShortcutSlot.allCases.first { shortcuts[$0]?.modifiers == modifiers && isKey(keyCode, of: $0) }
    }
}
