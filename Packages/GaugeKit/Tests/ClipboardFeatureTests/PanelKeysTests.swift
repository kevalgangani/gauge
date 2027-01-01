import AppKit
import Carbon.HIToolbox
import Testing

@testable import ClipboardFeature

/// Pins which keys the panel takes, and which go to its search field.
@Suite struct PanelKeysTests {
    /// What the panel does with a key. `plain` is what it types without Command, if that differs.
    private func command(
        _ characters: String, plain: String? = nil, code: Int, _ modifiers: NSEvent.ModifierFlags = [],
        searchIsEmpty: Bool = true, searchHasSelection: Bool = false, isComposing: Bool = false,
        isARepeat: Bool = false
    ) throws -> PanelCommand? {
        let event = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0,
                context: nil, characters: characters, charactersIgnoringModifiers: plain ?? characters,
                isARepeat: isARepeat, keyCode: UInt16(code)))
        return PanelKeys.command(
            for: event, searchIsEmpty: searchIsEmpty, searchHasSelection: searchHasSelection,
            isComposing: isComposing)
    }

    private static let arrows: NSEvent.ModifierFlags = [.function, .numericPad]

    @Test(arguments: [
        (kVK_LeftArrow, -1), (kVK_RightArrow, 1), (kVK_UpArrow, -1), (kVK_DownArrow, 1),
    ])
    func arrowsMove(_ code: Int, _ step: Int) throws {
        #expect(try command("\u{F700}", code: code, Self.arrows) == .move(step))
        #expect(try command("\u{F700}", code: code, Self.arrows.union(.shift)) == nil)
        #expect(try command("\u{F700}", code: code, Self.arrows.union(.command)) == nil)
    }

    @Test func leftAndRightMoveTheCursorInASearch() throws {
        #expect(try command("\u{F702}", code: kVK_LeftArrow, Self.arrows, searchIsEmpty: false) == nil)
        #expect(try command("\u{F703}", code: kVK_RightArrow, Self.arrows, searchIsEmpty: false) == nil)
        #expect(try command("\u{F700}", code: kVK_UpArrow, Self.arrows, searchIsEmpty: false) == .move(-1))
        #expect(try command("\u{F701}", code: kVK_DownArrow, Self.arrows, searchIsEmpty: false) == .move(1))
    }

    @Test(arguments: [(kVK_Return, "\r"), (kVK_ANSI_KeypadEnter, "\u{3}")])
    func returnPastes(_ code: Int, _ characters: String) throws {
        #expect(try command(characters, code: code) == .action(.paste))
        #expect(try command(characters, code: code, .shift) == .action(.pastePlain))
        #expect(try command(characters, code: code, [.numericPad, .capsLock]) == .action(.paste))
        #expect(try command(characters, code: code, .option) == nil)
    }

    @Test(arguments: [
        ("k", kVK_ANSI_K, PanelCommand.menu), ("p", kVK_ANSI_P, .action(.pin)), ("e", kVK_ANSI_E, .action(.edit)),
        ("c", kVK_ANSI_C, .action(.copy)), ("a", kVK_ANSI_A, .selectAll),
    ])
    func lettersWithCommand(_ letter: String, _ code: Int, _ expected: PanelCommand) throws {
        #expect(try command(letter, code: code, .command) == expected)
        #expect(try command(letter.uppercased(), code: code, [.command, .capsLock]) == expected)
        #expect(try command(letter, code: code) == nil)
        #expect(try command(letter, code: code, [.command, .option]) == nil)
        #expect(try command(letter, code: code, [.command, .shift]) == nil)
    }

    @Test func commandCCopiesTheCardUnlessSearchTextIsSelected() throws {
        #expect(try command("c", code: kVK_ANSI_C, .command, searchIsEmpty: false) == .action(.copy))
        #expect(
            try command("c", code: kVK_ANSI_C, .command, searchIsEmpty: false, searchHasSelection: true) == nil)
    }

    @Test func commandASelectsTheSearchTextFirst() throws {
        #expect(try command("a", code: kVK_ANSI_A, .command, searchIsEmpty: false) == nil)
    }

    /// C is where QWERTY has I, and there is a Dvorak that is QWERTY while Command is held. Others have no Latin
    /// letters without Command.
    @Test func lettersAreThoseOfTheLayout() throws {
        #expect(try command("c", code: kVK_ANSI_I, .command) == .action(.copy))
        #expect(try command("j", code: kVK_ANSI_C, .command) == nil)
        #expect(try command("c", plain: "j", code: kVK_ANSI_C, .command) == .action(.copy))
        #expect(try command("i", plain: "c", code: kVK_ANSI_I, .command) == nil)
        #expect(try command("c", plain: "с", code: kVK_ANSI_C, .command) == .action(.copy))
    }

    private static let digitKeys = [
        kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9,
    ]
    private static let keypadKeys = [
        kVK_ANSI_Keypad1, kVK_ANSI_Keypad2, kVK_ANSI_Keypad3, kVK_ANSI_Keypad4, kVK_ANSI_Keypad5,
        kVK_ANSI_Keypad6, kVK_ANSI_Keypad7, kVK_ANSI_Keypad8, kVK_ANSI_Keypad9,
    ]

    @Test(arguments: 1...9) func digitsPasteThatCard(_ number: Int) throws {
        let key = Self.digitKeys[number - 1]
        #expect(try command("\(number)", code: key, .command) == .quickPaste(number))
        #expect(
            try command("\(number)", code: Self.keypadKeys[number - 1], [.command, .numericPad])
                == .quickPaste(number))
        #expect(try command("\(number)", code: key) == nil)
        // AZERTY has a sign there, and the digit with Shift.
        let sign = ["&", "é", "\"", "'", "(", "§", "è", "!", "ç"][number - 1]
        #expect(try command(sign, code: key, .command) == .quickPaste(number))
        #expect(try command(sign, plain: "\(number)", code: key, [.command, .shift]) == .quickPaste(number))
        // With Shift, a US keyboard has no digit there.
        #expect(try command("\(number)", plain: "!", code: key, [.command, .shift]) == nil)
    }

    @Test func otherSignsAreNoDigits() throws {
        #expect(try command("0", code: kVK_ANSI_0, .command) == nil)
        #expect(try command("²", code: kVK_ISO_Section, .command) == nil)
    }

    @Test func deleteTakesCommand() throws {
        #expect(try command("\u{7F}", code: kVK_Delete, .command) == .action(.delete))
        #expect(try command("\u{7F}", code: kVK_Delete) == nil)
        #expect(try command("\u{7F}", code: kVK_Delete, [.command, .option]) == nil)
    }

    /// There it deletes what was typed, as in any field.
    @Test func commandDeleteInASearchIsTheFields() throws {
        for isARepeat in [false, true] {
            #expect(
                try command("\u{7F}", code: kVK_Delete, .command, searchIsEmpty: false, isARepeat: isARepeat) == nil)
        }
        // Once the field is empty, the key that is still held doesn't go on to the cards.
        #expect(try command("\u{7F}", code: kVK_Delete, .command, isARepeat: true) == .ignore)
    }

    @Test(arguments: [
        ("\u{7F}", kVK_Delete, true), ("c", kVK_ANSI_C, true), ("p", kVK_ANSI_P, true), ("k", kVK_ANSI_K, true),
        ("1", kVK_ANSI_1, true), ("\r", kVK_Return, false), (" ", kVK_Space, false), ("\u{1B}", kVK_Escape, false),
    ])
    func aHeldKeyActsOnce(_ characters: String, _ code: Int, _ withCommand: Bool) throws {
        let modifiers: NSEvent.ModifierFlags = withCommand ? .command : []
        #expect(try command(characters, code: code, modifiers) != nil)
        #expect(try command(characters, code: code, modifiers, isARepeat: true) == .ignore)
    }

    @Test func aHeldArrowGoesOn() throws {
        #expect(try command("\u{F703}", code: kVK_RightArrow, Self.arrows, isARepeat: true) == .move(1))
        #expect(try command("a", code: kVK_ANSI_A, isARepeat: true) == nil)
        #expect(try command(" ", code: kVK_Space, searchIsEmpty: false, isARepeat: true) == nil)
    }

    @Test func escapeCloses() throws {
        #expect(try command("\u{1B}", code: kVK_Escape) == .close)
        #expect(try command("\u{1B}", code: kVK_Escape, searchIsEmpty: false) == .close)
    }

    @Test func spaceIsTypedOnceThereIsASearch() throws {
        #expect(try command(" ", code: kVK_Space) == .action(.quickLook))
        #expect(try command(" ", code: kVK_Space, searchIsEmpty: false) == nil)
        #expect(try command(" ", code: kVK_Space, .shift) == nil)
    }

    /// Keys an input method takes to choose what to write.
    @Test(arguments: [("\r", kVK_Return), (" ", kVK_Space), ("\u{1B}", kVK_Escape), ("\u{F701}", kVK_DownArrow)])
    func nothingIsTakenWhileTextIsComposed(_ characters: String, _ code: Int) throws {
        let modifiers = code == kVK_DownArrow ? Self.arrows : []
        #expect(try command(characters, code: code, modifiers) != nil)
        #expect(try command(characters, code: code, modifiers, isComposing: true) == nil)
    }

    @Test func onlyAPressedKeyCounts() throws {
        let event = try #require(
            NSEvent.keyEvent(
                with: .keyUp, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
        #expect(
            PanelKeys.command(for: event, searchIsEmpty: true, searchHasSelection: false, isComposing: false) == nil)
    }
}
