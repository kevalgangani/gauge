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

/// What a key does in a dialog of the panel.
enum DialogCommand {
    case cancel, confirm
    /// Nothing, and the field mustn't get it either.
    case ignore
}

/// What becomes of a key with Command that isn't the panel's own.
enum LeftoverKey {
    /// Gauge's main menu gets it, where the commands for editing are.
    case menu
    /// The search field gets it, past the menu.
    case field
    case close
    /// It is swallowed. The menu bar shows the menus of another app, so Gauge mustn't quit or hide.
    case nothing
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

    /// What the key of `event` does while a dialog is open; nil when its field or buttons get it. `writesReturn`:
    /// whether Return is a new line there. A held key does nothing here.
    static func dialogCommand(for event: NSEvent, writesReturn: Bool, isComposing: Bool) -> DialogCommand? {
        guard event.type == .keyDown, !isComposing else { return nil }
        let (key, keys) = (Int(event.keyCode), event.modifierFlags.intersection([.command, .shift, .option, .control]))
        let command: DialogCommand? =
            if key == kVK_Escape || keys == .command && letter(of: event) == "." {
                .cancel
            } else if isReturn(key) {
                keys == .command ? .confirm : writesReturn ? nil : keys.isEmpty ? .confirm : .ignore
            } else {
                // The panel would close, and what was typed be lost.
                keys == .command && letter(of: event) == "w" ? .ignore : nil
            }
        return event.isARepeat && command != nil ? .ignore : command
    }

    /// What the key of `event` does while Quick Look is open; nil when the main menu gets it. `hasSelection`: whether
    /// some of the text it shows is selected.
    static func quickLookCommand(for event: NSEvent, hasSelection: Bool) -> PanelCommand? {
        let command = command(
            for: event, searchIsEmpty: true, searchHasSelection: hasSelection, isComposing: false)
        switch command {
        case .move, .close, .action(.quickLook), .action(.paste), .action(.pastePlain), .action(.copy): return command
        // To copy what is selected.
        case nil where event.modifierFlags.contains(.command): return nil
        // What is typed would search, and the item that is shown could go from the list.
        default: return .ignore
        }
    }

    /// Whether it is ⌘C, which copies what is selected.
    static func isCopy(_ event: NSEvent) -> Bool {
        event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command && letter(of: event) == "c"
    }

    /// What becomes of a key with Command for which ``command(for:searchIsEmpty:searchHasSelection:isComposing:)`` has
    /// nothing.
    static func leftover(_ event: NSEvent) -> LeftoverKey {
        if fieldKeys.contains(Int(event.keyCode)) { return .field }
        let others = event.modifierFlags.intersection([.shift, .option, .control])
        return switch letter(of: event) {
        case "w" where others.isEmpty: .close
        case "z" where others == .shift: .menu
        case "x", "c", "v", "a", "z", ",": others.isEmpty ? .menu : .nothing
        default: .nothing
        }
    }

    /// With Command they move in a text or delete some of it.
    private static let fieldKeys: Set = [
        kVK_Delete, kVK_ForwardDelete, kVK_LeftArrow, kVK_RightArrow, kVK_UpArrow, kVK_DownArrow, kVK_Home, kVK_End,
    ]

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
