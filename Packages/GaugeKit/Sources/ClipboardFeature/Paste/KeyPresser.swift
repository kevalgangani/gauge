import Carbon.HIToolbox
import CoreGraphics
import Foundation

/// Presses ⌘V, and finds the key for it.
@MainActor
enum KeyPresser {
    /// Where V is on most keyboards.
    private static let usualV = CGKeyCode(kVK_ANSI_V)

    /// The key that gives `character` while Command is held, in a keyboard layout as macOS describes it
    /// (`kTISPropertyUnicodeKeyLayoutData`). Some layouts change with Command.
    static func keyCode(for character: Character, layout: Data) -> CGKeyCode? {
        layout.withUnsafeBytes { bytes in
            guard bytes.count >= MemoryLayout<UCKeyboardLayout>.size,
                let layout = bytes.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self)
            else { return nil }
            return (0...127).first { text(of: $0, layout: layout) == String(character) }
        }
    }

    private static func text(of key: CGKeyCode, layout: UnsafePointer<UCKeyboardLayout>) -> String? {
        var deadKeys: UInt32 = 0
        var length = 0
        var characters = [UniChar](repeating: 0, count: 4)
        let status = UCKeyTranslate(
            layout, key, UInt16(kUCKeyActionDown), UInt32(cmdKey >> 8), UInt32(LMGetKbdType()),
            OptionBits(kUCKeyTranslateNoDeadKeysMask), &deadKeys, characters.count, &length, &characters)
        return status == noErr ? String(decoding: characters.prefix(length), as: UTF16.self).lowercased() : nil
    }

    /// The description of a layout; nil for an input method, which has none of its own.
    static func layout(of source: TISInputSource) -> Data? {
        TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData).map {
            Unmanaged<CFData>.fromOpaque($0).takeUnretainedValue() as Data
        }
    }

    /// Whether Command, Shift, Option or Control is held on a keyboard.
    static func modifiersAreDown() -> Bool {
        let held = CGEventSource.flagsState(.hidSystemState)
        return !held.isDisjoint(with: [.maskCommand, .maskShift, .maskAlternate, .maskControl])
    }

    /// Presses and releases ⌘V in the app in front. Whether the events could be made.
    static func pressPaste() -> Bool {
        let layout = TISCopyCurrentKeyboardLayoutInputSource().flatMap { layout(of: $0.takeRetainedValue()) }
        let key = layout.flatMap { keyCode(for: "v", layout: $0) } ?? usualV
        // A state of its own leaves out any key the user holds.
        let source = CGEventSource(stateID: .privateState)
        let events = [true, false].compactMap {
            CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: $0)
        }
        guard events.count == 2 else { return false }
        for event in events {
            event.flags = .maskCommand
            event.post(tap: .cgSessionEventTap)
        }
        return true
    }
}
