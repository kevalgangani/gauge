import Foundation

/// A key as it was pressed.
struct KeyPress: Equatable, Sendable {
    let keyCode: UInt16
    var modifiers: KeyModifiers
    /// Whether it is repeating because it is held down.
    var isRepeat = false
}

/// What a key does while the switcher is open.
enum SessionCommand: Equatable, Sendable {
    case move(forward: Bool, wraps: Bool)
    case moveVertically(down: Bool)
    case moveWithinApp(forward: Bool)
    case choose
    case cancel
    case closeWindow
    case quitApp
    case deleteLast
    case type(String)
}

/// Works out what the keys do while the switcher is open.
struct SessionKeys: Equatable, Sendable {
    var table: ShortcutTable
    var layout: KeyboardLayout

    /// What `press` does in a switcher opened by `slot`; nil for nothing. Either way it reaches no
    /// other app.
    func command(for press: KeyPress, openedBy slot: ShortcutSlot, isFiltering: Bool) -> SessionCommand? {
        if press.keyCode == KeyCode.escape { return .cancel }
        var press = press
        // Down only because the opening shortcut has it, it means nothing for any key.
        if table.shortcuts[slot]?.modifiers.contains(.shift) == true { press.modifiers.remove(.shift) }
        for stepping in [slot, .apps] where table.isKey(press.keyCode, of: stepping) {
            let isBackwards = table.isBackwards(stepping, modifiers: press.modifiers)
            return .move(forward: !isBackwards, wraps: !press.isRepeat)
        }
        if table.isKey(press.keyCode, of: .windows) {
            return isFiltering ? nil : .moveWithinApp(forward: !table.isBackwards(.windows, modifiers: press.modifiers))
        }
        return namedKey(press) ?? letter(press, isFiltering: isFiltering)
    }

    private func namedKey(_ press: KeyPress) -> SessionCommand? {
        switch press.keyCode {
        case KeyCode.leftArrow: .move(forward: false, wraps: !press.isRepeat)
        case KeyCode.rightArrow: .move(forward: true, wraps: !press.isRepeat)
        case KeyCode.upArrow: .moveVertically(down: false)
        case KeyCode.downArrow: .moveVertically(down: true)
        case KeyCode.returnKey, KeyCode.enter: .choose
        case KeyCode.delete: .deleteLast
        default: nil
        }
    }

    private func letter(_ press: KeyPress, isFiltering: Bool) -> SessionCommand? {
        if !press.isRepeat, !isFiltering {
            switch layout.commandLetter(for: press.keyCode) {
            case "w": return .closeWindow
            case "q": return .quitApp
            default: break
            }
        }
        return layout.text(for: press.keyCode, shift: press.modifiers.contains(.shift)).map(SessionCommand.type)
    }
}
