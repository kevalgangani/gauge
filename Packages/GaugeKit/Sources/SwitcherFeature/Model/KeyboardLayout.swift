import Carbon.HIToolbox
import Foundation

/// What the keys of the current keyboard type.
///
/// Keys pressed with ⌘ or ⌥ held come with other characters, or none, so the switcher works out
/// what each key would type by itself.
struct KeyboardLayout: Equatable, Sendable {
    /// Apple's `uchr` table, or nil when the layout has none; then keys are taken for US ones.
    private let table: Data?
    private let keyboardType: UInt32
    /// The keys that type ` without a modifier.
    private(set) var backtickKeys: Set<UInt16> = []
    /// Whether any key types a letter from a to z.
    private var hasLatinLetters = false

    /// The keys that can type: letters, digits and signs, but not the keypad.
    private static let typingKeys = UInt16(0)...UInt16(50)

    init(table: Data?, keyboardType: UInt32 = UInt32(LMGetKbdType())) {
        self.table = table
        self.keyboardType = keyboardType
        for key in Self.typingKeys {
            guard let typed = translate(key, shift: false, deadKeys: false) else { continue }
            if typed == "`" { backtickKeys.insert(key) }
            if typed.count == 1, let letter = typed.first, letter.isASCII, letter.isLetter { hasLatinLetters = true }
        }
    }

    /// The layout in use now. While an input method is in use, such as one for Japanese, it is the
    /// layout beneath it.
    @MainActor static func current() -> KeyboardLayout {
        KeyboardLayout(source: TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue())
    }

    init(source: TISInputSource?) {
        let property = source.flatMap { TISGetInputSourceProperty($0, kTISPropertyUnicodeKeyLayoutData) }
        self.init(table: property.map { Unmanaged<CFData>.fromOpaque($0).takeUnretainedValue() as Data })
    }

    /// What a key types, with ⇧ or without. Nil for one that types nothing by itself, such as an
    /// arrow or a key for an accent: accents don't matter when filtering.
    func text(for keyCode: UInt16, shift: Bool) -> String? {
        guard let typed = translate(keyCode, shift: shift, deadKeys: true), !typed.isEmpty,
            typed.unicodeScalars.allSatisfy({ $0.properties.generalCategory != .control })
        else { return nil }
        return typed
    }

    /// The letter a command such as W goes by: the one the key types, or where there are no Latin
    /// letters, the one in its place on a US keyboard.
    func commandLetter(for keyCode: UInt16) -> Character? {
        if hasLatinLetters { return translate(keyCode, shift: false, deadKeys: false)?.lowercased().first }
        switch Int(keyCode) {
        case kVK_ANSI_Q: return "q"
        case kVK_ANSI_W: return "w"
        default: return nil
        }
    }

    /// What the table says a key types. With `deadKeys`, a key for an accent gives nothing.
    private func translate(_ keyCode: UInt16, shift: Bool, deadKeys: Bool) -> String? {
        table?.withUnsafeBytes { bytes -> String? in
            guard let layout = bytes.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self) else { return nil }
            var state: UInt32 = 0
            var length = 0
            var characters = [UniChar](repeating: 0, count: 8)
            // The table wants the modifiers as Carbon has them, moved down by a byte.
            let modifiers = UInt32(shift ? shiftKey >> 8 : 0)
            let options = deadKeys ? 0 : OptionBits(1 << kUCKeyTranslateNoDeadKeysBit)
            let result = UCKeyTranslate(
                layout, keyCode, UInt16(kUCKeyActionDown), modifiers, keyboardType, options, &state,
                characters.count, &length, &characters)
            return result == noErr ? String(utf16CodeUnits: characters, count: length) : nil
        }
    }
}
