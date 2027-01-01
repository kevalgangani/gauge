import AppKit
import Carbon.HIToolbox

/// What a key does in the panel.
enum PanelCommand: Equatable {
    /// Selects the item so many places further on.
    case move(Int)
    case action(PanelAction)
    /// Pastes the item at this place, counted from 1.
    case quickPaste(Int)
    /// Opens the menu with all actions.
    case menu
    case close, selectAll
    /// Does nothing, and the search field mustn't get the key either: it is a held one that did something before.
    case ignore
}

/// Tells the keys of the panel from those its search field gets.
enum PanelKeys {
    /// What the key of `event` does; nil when the search field gets it.
    ///
    /// `isComposing`: whether an input method is writing in the field (`hasMarkedText()` of its editor). It needs the
    /// arrows, Return, Space and Escape then. A held key that acts only once gives ``PanelCommand/ignore`` from then
    /// on, which isn't the field's either.
    static func command(
        for event: NSEvent, searchIsEmpty: Bool, searchHasSelection: Bool, isComposing: Bool
    ) -> PanelCommand? {
        guard event.type == .keyDown, !isComposing,
            let command = command(of: event, searchIsEmpty: searchIsEmpty, searchHasSelection: searchHasSelection)
        else { return nil }
        // A held key moves on and on, but pastes or deletes once.
        if event.isARepeat, case .move = command { return command }
        return event.isARepeat ? .ignore : command
    }

    private static func command(
        of event: NSEvent, searchIsEmpty: Bool, searchHasSelection: Bool
    ) -> PanelCommand? {
        // Arrows and the keypad have marks of their own, and Caps Lock changes nothing.
        switch event.modifierFlags.intersection([.command, .shift, .option, .control]) {
        case []: return plain(Int(event.keyCode), searchIsEmpty: searchIsEmpty)
        case .shift: return isReturn(Int(event.keyCode)) ? .action(.pastePlain) : nil
        case .command:
            return withCommand(event, searchIsEmpty: searchIsEmpty, searchHasSelection: searchHasSelection)
        case [.command, .shift]:
            // Where the digits are typed with Shift. This text knows of Shift, and the other may not.
            return digit(in: event.charactersIgnoringModifiers).map { .quickPaste($0) }
        default: return nil
        }
    }

    private static func plain(_ key: Int, searchIsEmpty: Bool) -> PanelCommand? {
        switch key {
        case kVK_UpArrow: .move(-1)
        case kVK_DownArrow: .move(1)
        case kVK_LeftArrow where searchIsEmpty: .move(-1)
        case kVK_RightArrow where searchIsEmpty: .move(1)
        case kVK_Space where searchIsEmpty: .action(.quickLook)
        case kVK_Escape: .close
        default: isReturn(key) ? .action(.paste) : nil
        }
    }

    private static func withCommand(
        _ event: NSEvent, searchIsEmpty: Bool, searchHasSelection: Bool
    ) -> PanelCommand? {
        // In a search it deletes what was typed.
        if Int(event.keyCode) == kVK_Delete { return searchIsEmpty ? .action(.delete) : nil }
        return switch letter(of: event) {
        case "k": .menu
        case "p": .action(.pin)
        case "e": .action(.edit)
        case "c": searchHasSelection ? nil : .action(.copy)
        case "a": searchIsEmpty ? .selectAll : nil
        default: digit(of: event).map { .quickPaste($0) }
        }
    }

    private static func isReturn(_ key: Int) -> Bool { key == kVK_Return || key == kVK_ANSI_KeypadEnter }

    /// The letter the keyboard layout gives while Command is held, as for a menu's keys: some layouts change with
    /// Command, and those without Latin letters have them then.
    private static func letter(of event: NSEvent) -> String? {
        if let typed = event.characters, typed.first?.isASCII == true { return typed.lowercased() }
        return event.charactersIgnoringModifiers?.lowercased()
    }

    /// The digit from 1 to 9 on the key. AZERTY and others have a sign there without Shift, so its place counts too.
    private static func digit(of event: NSEvent) -> Int? {
        digit(in: event.characters) ?? digit(in: event.charactersIgnoringModifiers) ?? digitKeys[Int(event.keyCode)]
    }

    private static func digit(in text: String?) -> Int? {
        // Not a raised one, which has a key of its own on AZERTY.
        guard let scalar = text?.unicodeScalars.first, scalar.properties.generalCategory == .decimalNumber,
            let value = Character(scalar).wholeNumberValue, value > 0
        else { return nil }
        return value
    }

    private static let digitKeys = [
        kVK_ANSI_1: 1, kVK_ANSI_2: 2, kVK_ANSI_3: 3, kVK_ANSI_4: 4, kVK_ANSI_5: 5, kVK_ANSI_6: 6, kVK_ANSI_7: 7,
        kVK_ANSI_8: 8, kVK_ANSI_9: 9, kVK_ANSI_Keypad1: 1, kVK_ANSI_Keypad2: 2, kVK_ANSI_Keypad3: 3,
        kVK_ANSI_Keypad4: 4, kVK_ANSI_Keypad5: 5, kVK_ANSI_Keypad6: 6, kVK_ANSI_Keypad7: 7, kVK_ANSI_Keypad8: 8,
        kVK_ANSI_Keypad9: 9,
    ]
}
