import HotkeyKit

/// Keeps hotkeys in memory.
@MainActor
final class MemoryHotkeyStore: HotkeyStoring {
    private var hotkeys: [String: Hotkey] = [:]
    func hotkey(named name: String) -> Hotkey? { hotkeys[name] }
    func setHotkey(_ hotkey: Hotkey?, named name: String) { hotkeys[name] = hotkey }
}
