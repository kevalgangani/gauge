import Carbon.HIToolbox
import CoreGraphics
import Foundation
import HotkeyKit

/// The modifier keys of a shortcut. The raw value is what is stored.
struct KeyModifiers: OptionSet, Hashable, Sendable {
    let rawValue: Int

    static let command = Self(rawValue: 1)
    static let option = Self(rawValue: 2)
    static let control = Self(rawValue: 4)
    static let shift = Self(rawValue: 8)
    static let all: Self = [.command, .option, .control, .shift]

    /// Each modifier's bit in an event's flags.
    private static let flags: [(modifier: Self, flag: CGEventFlags)] = [
        (.command, .maskCommand), (.option, .maskAlternate), (.control, .maskControl), (.shift, .maskShift),
    ]
    /// Each modifier's bit in Carbon, which ``Hotkey`` uses.
    private static let carbonBits: [(modifier: Self, bit: Int)] = [
        (.command, cmdKey), (.option, optionKey), (.control, controlKey), (.shift, shiftKey),
    ]

    init(rawValue: Int) {
        self.rawValue = rawValue
    }

    /// The modifiers down in an event; Caps Lock, fn and the rest are left out.
    init(_ flags: CGEventFlags) {
        self = Self.flags.reduce(into: []) { if flags.contains($1.flag) { $0.insert($1.modifier) } }
    }

    /// The modifiers in Carbon's bits.
    var carbon: Int {
        Self.carbonBits.reduce(0) { contains($1.modifier) ? $0 | $1.bit : $0 }
    }

    /// Their signs, in the order menus have them.
    var symbols: String {
        let signs: [(modifier: Self, sign: String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        return signs.filter { contains($0.modifier) }.map(\.sign).joined()
    }

    /// Whether one of ⌘, ⌥ and ⌃ is among them. Without one, the switcher would have nothing to
    /// stay open by and ordinary typing would open it.
    var canHoldSwitcherOpen: Bool { !isDisjoint(with: [.command, .option, .control]) }
}

/// A key with modifiers that opens the switcher.
struct SwitcherShortcut: Hashable, Sendable, Codable {
    /// macOS's virtual key code: a place on the keyboard, whatever it types.
    let keyCode: UInt16
    let modifiers: KeyModifiers

    /// Whatever an event can give, so that keys once recorded can always be read again. Most have
    /// seven bits, but the keys of the top row have higher ones while they aren't F keys.
    private static let keyCodes = 0...Int(UInt16.max)

    private enum CodingKeys: String, CodingKey {
        case keyCode, modifiers
    }

    init(keyCode: UInt16, modifiers: KeyModifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// Reads a stored shortcut, for example `{"keyCode":48,"modifiers":1}`. Nil when it can't be
    /// read or couldn't be a shortcut: a key code or modifiers that don't exist, or no ⌘, ⌥ or ⌃.
    init?(data: Data) {
        guard let stored = try? JSONDecoder().decode(Self.self, from: data) else { return nil }
        self = stored
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let keyCode = try container.decode(Int.self, forKey: .keyCode)
        let modifiers = KeyModifiers(rawValue: try container.decode(Int.self, forKey: .modifiers))
        guard Self.keyCodes.contains(keyCode), KeyModifiers.all.isSuperset(of: modifiers), modifiers.canHoldSwitcherOpen
        else {
            throw DecodingError.dataCorruptedError(
                forKey: .modifiers, in: container, debugDescription: "Not a shortcut the switcher can use")
        }
        self.init(keyCode: UInt16(keyCode), modifiers: modifiers)
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Int(keyCode), forKey: .keyCode)
        try container.encode(modifiers.rawValue, forKey: .modifiers)
    }

    /// The stored form, always with the same bytes for the same shortcut.
    var data: Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return try? encoder.encode(self)
    }

    /// How menus write it on the current keyboard, for example "⌘⇥".
    @MainActor var displayText: String {
        // The keyboard's table ends there, and menus know no such keys.
        guard keyCode > KeyCode.lastInTable else {
            return Hotkey(carbonKeyCode: Int(keyCode), carbonModifiers: modifiers.carbon).displayText
        }
        return [modifiers.symbols, KeyCode.nameOutsideTable(keyCode)].filter { !$0.isEmpty }.joined(separator: " ")
    }
}

/// Which of the three shortcuts, and so which list it opens.
enum ShortcutSlot: String, CaseIterable, Sendable {
    /// Every app and window the settings allow.
    case apps
    /// The windows of the app in front.
    case windows
    /// Every app's windows, without entries for apps that have none.
    case allWindows

    /// The keys used until the user picks others: ⌘Tab, ⌘` and ⌥Tab.
    var standard: SwitcherShortcut {
        switch self {
        case .apps: SwitcherShortcut(keyCode: KeyCode.tab, modifiers: .command)
        case .windows: SwitcherShortcut(keyCode: KeyCode.backtick, modifiers: .command)
        case .allWindows: SwitcherShortcut(keyCode: KeyCode.tab, modifiers: .option)
        }
    }
}

/// The keys the switcher knows by their place on the keyboard.
enum KeyCode {
    static let tab = UInt16(kVK_Tab)
    /// ` on a US keyboard; other layouts can have it elsewhere (``KeyboardLayout/backtickKeys``).
    static let backtick = UInt16(kVK_ANSI_Grave)
    static let escape = UInt16(kVK_Escape)
    static let returnKey = UInt16(kVK_Return)
    static let enter = UInt16(kVK_ANSI_KeypadEnter)
    static let delete = UInt16(kVK_Delete)
    static let leftArrow = UInt16(kVK_LeftArrow)
    static let rightArrow = UInt16(kVK_RightArrow)
    static let downArrow = UInt16(kVK_DownArrow)
    static let upArrow = UInt16(kVK_UpArrow)

    /// The last one that a keyboard layout says something about.
    static let lastInTable: UInt16 = 127
    /// What is printed on the keys of the top row for opening Launchpad and Mission Control, which
    /// type nothing.
    static let launchpad: UInt16 = 131
    static let missionControl: UInt16 = 160

    /// What to call a key that keyboard layouts leave out.
    static func nameOutsideTable(_ keyCode: UInt16) -> String {
        switch keyCode {
        case launchpad: String(localized: "Launchpad", bundle: .module)
        case missionControl: String(localized: "Mission Control", bundle: .module)
        default: String(localized: "Key \(Int(keyCode))", bundle: .module)
        }
    }
}
