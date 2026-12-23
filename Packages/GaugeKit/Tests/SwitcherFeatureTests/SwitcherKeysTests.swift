import Carbon.HIToolbox
import Foundation
import Testing

@testable import SwitcherFeature

/// Keyboard layouts that come with macOS, read without switching to them.
@MainActor
enum TestLayout {
    static func named(_ name: String) throws -> KeyboardLayout {
        let filter = [kTISPropertyInputSourceID as String: "com.apple.keylayout.\(name)"] as CFDictionary
        let sources = TISCreateInputSourceList(filter, true)?.takeRetainedValue() as? [TISInputSource]
        let source = try #require(sources?.first, "macOS has no layout called \(name)")
        return KeyboardLayout(source: source)
    }
}

/// What each key does while the switcher is open.
@MainActor
struct SessionKeysTests {
    private static let standard = ShortcutTable(
        [
            .apps: ShortcutSlot.apps.standard, .windows: ShortcutSlot.windows.standard,
            .allWindows: ShortcutSlot.allWindows.standard,
        ], backtickKeys: [50])

    private func command(
        _ keyCode: Int, _ modifiers: KeyModifiers = .command, isRepeat: Bool = false,
        openedBy slot: ShortcutSlot = .apps,
        isFiltering: Bool = false, layout: String = "US", table: ShortcutTable = standard
    ) throws -> SessionCommand? {
        let layout = try TestLayout.named(layout)
        var table = table
        table.backtickKeys = layout.backtickKeys
        return SessionKeys(table: table, layout: layout).command(
            for: KeyPress(keyCode: UInt16(keyCode), modifiers: modifiers, isRepeat: isRepeat), openedBy: slot,
            isFiltering: isFiltering)
    }

    @Test func theOpeningKeyAndThatOfAppsStep() throws {
        #expect(try command(kVK_Tab) == .move(forward: true, wraps: true))
        #expect(try command(kVK_Tab, [.command, .shift]) == .move(forward: false, wraps: true))
        #expect(try command(kVK_Tab, isRepeat: true) == .move(forward: true, wraps: false))
        #expect(try command(kVK_ANSI_Grave, openedBy: .windows) == .move(forward: true, wraps: true))
        #expect(
            try command(kVK_ANSI_Grave, [.command, .shift], openedBy: .windows) == .move(forward: false, wraps: true))
        #expect(try command(kVK_Tab, openedBy: .windows) == .move(forward: true, wraps: true))
        #expect(try command(kVK_Tab, .option, openedBy: .allWindows) == .move(forward: true, wraps: true))
    }

    @Test func shiftInTheShortcutItselfIsNeverBackwards() throws {
        let table = ShortcutTable([.apps: SwitcherShortcut(keyCode: UInt16(kVK_Tab), modifiers: [.option, .shift])])
        #expect(try command(kVK_Tab, [.option, .shift], table: table) == .move(forward: true, wraps: true))
    }

    /// It is held all along, so it says nothing about the other keys either.
    @Test func shiftInTheOpeningShortcutMeansNothingForOtherKeys() throws {
        let table = ShortcutTable([
            .apps: ShortcutSlot.apps.standard, .windows: ShortcutSlot.windows.standard,
            .allWindows: SwitcherShortcut(keyCode: UInt16(kVK_ANSI_A), modifiers: [.command, .shift]),
        ])
        func command(_ keyCode: Int) throws -> SessionCommand? {
            try self.command(keyCode, [.command, .shift], openedBy: .allWindows, table: table)
        }
        #expect(try command(kVK_ANSI_A) == .move(forward: true, wraps: true))
        #expect(try command(kVK_Tab) == .move(forward: true, wraps: true))
        #expect(try command(kVK_ANSI_Grave) == .moveWithinApp(forward: true))
        #expect(try command(kVK_ANSI_1) == .type("1"))
        // With another shortcut, ⇧ was pressed on purpose.
        let tab = try self.command(kVK_Tab, [.command, .shift], openedBy: .windows, table: table)
        #expect(tab == .move(forward: false, wraps: true))
    }

    @Test func arrows() throws {
        #expect(try command(kVK_LeftArrow) == .move(forward: false, wraps: true))
        #expect(try command(kVK_RightArrow) == .move(forward: true, wraps: true))
        #expect(try command(kVK_RightArrow, isRepeat: true) == .move(forward: true, wraps: false))
        #expect(try command(kVK_UpArrow) == .moveVertically(down: false))
        #expect(try command(kVK_DownArrow, isRepeat: true) == .moveVertically(down: true))
    }

    @Test func theKeyOfWindowsStaysWithinTheApp() throws {
        #expect(try command(kVK_ANSI_Grave) == .moveWithinApp(forward: true))
        #expect(try command(kVK_ANSI_Grave, [.command, .shift]) == .moveWithinApp(forward: false))
        #expect(try command(kVK_ANSI_Grave, isFiltering: true) == nil)
        // On a German keyboard ` is an accent, typed with ⇧ and another key, so ⌘` keeps its place.
        #expect(try command(kVK_ANSI_Grave, layout: "German") == .moveWithinApp(forward: true))
    }

    @Test func anyKeyThatTypesABacktickCounts() throws {
        // ISO keyboards with a British layout type ` on the key left of 1, code 10 there.
        let layout = try TestLayout.named("British")
        #expect(!layout.backtickKeys.isEmpty)
        for key in layout.backtickKeys {
            #expect(try command(Int(key), layout: "British") == .moveWithinApp(forward: true))
        }
        let other = ShortcutTable([
            .apps: ShortcutSlot.apps.standard, .windows: SwitcherShortcut(keyCode: 5, modifiers: .command),
        ])
        #expect(try command(kVK_ANSI_Grave, table: other) == .type("`"))
        #expect(try command(5, table: other) == .moveWithinApp(forward: true))
    }

    @Test func choosingCancellingAndDeleting() throws {
        for isFiltering in [false, true] {
            #expect(try command(kVK_Return, isFiltering: isFiltering) == .choose)
            #expect(try command(kVK_ANSI_KeypadEnter, isFiltering: isFiltering) == .choose)
            #expect(try command(kVK_Escape, isFiltering: isFiltering) == .cancel)
            #expect(try command(kVK_Delete, isFiltering: isFiltering) == .deleteLast)
        }
    }

    @Test func closingAndQuittingOnlyOnAFreshPressWithoutText() throws {
        #expect(try command(kVK_ANSI_W) == .closeWindow)
        #expect(try command(kVK_ANSI_Q) == .quitApp)
        #expect(try command(kVK_ANSI_W, isRepeat: true) == .type("w"))
        #expect(try command(kVK_ANSI_W, isFiltering: true) == .type("w"))
        #expect(try command(kVK_ANSI_Q, [.command, .shift], isFiltering: true) == .type("Q"))
    }

    @Test func lettersGoByWhatTheLayoutTypes() throws {
        // AZERTY has A and Z where a US keyboard has Q and W.
        #expect(try command(kVK_ANSI_Q, layout: "French") == .type("a"))
        #expect(try command(kVK_ANSI_W, layout: "French") == .type("z"))
        #expect(try command(kVK_ANSI_A, layout: "French") == .quitApp)
        #expect(try command(kVK_ANSI_Z, layout: "French") == .closeWindow)
    }

    @Test func lettersGoByPlaceWhereThereAreNoLatinOnes() throws {
        #expect(try command(kVK_ANSI_Q, layout: "Russian") == .quitApp)
        #expect(try command(kVK_ANSI_W, layout: "Russian") == .closeWindow)
        #expect(try command(kVK_ANSI_W, layout: "Russian", isFilteringTrue: ()) == .type("ц"))
        #expect(try command(kVK_ANSI_A, layout: "Russian") == .type("ф"))
    }

    private func command(_ keyCode: Int, layout: String, isFilteringTrue: Void) throws -> SessionCommand? {
        try command(keyCode, isFiltering: true, layout: layout)
    }

    @Test func otherKeysTypeWhateverTheModifiersWouldMakeOfThem() throws {
        #expect(try command(kVK_ANSI_E, [.command, .option]) == .type("e"))
        #expect(try command(kVK_ANSI_E, [.command, .shift]) == .type("E"))
        #expect(try command(kVK_ANSI_1) == .type("1"))
        #expect(try command(kVK_Space) == .type(" "))
        #expect(try command(kVK_F5) == nil)
        #expect(try command(kVK_Home) == nil)
        #expect(KeyboardLayout(table: nil).text(for: 0, shift: false) == nil)
        #expect(KeyboardLayout(table: nil).commandLetter(for: 13) == "w")
    }
}

/// Which keys reach the app behind, and when the switcher opens and ends.
struct KeyRouterTests {
    private var router = KeyRouter(
        table: ShortcutTable(
            [
                .apps: ShortcutSlot.apps.standard, .windows: ShortcutSlot.windows.standard,
                .allWindows: ShortcutSlot.allWindows.standard,
            ], backtickKeys: [50]))
    private let tab = KeyCode.tab
    private static let commandKey: UInt16 = 0x37

    private func press(_ key: UInt16, _ modifiers: KeyModifiers = .command, isRepeat: Bool = false) -> KeyEvent {
        KeyEvent(kind: .pressed(isRepeat: isRepeat), keyCode: key, modifiers: modifiers)
    }
    private func release(_ key: UInt16, _ modifiers: KeyModifiers = []) -> KeyEvent {
        KeyEvent(kind: .released, keyCode: key, modifiers: modifiers)
    }
    private func modifier(isDown: Bool, _ modifiers: KeyModifiers) -> KeyEvent {
        KeyEvent(kind: .modifier(isDown: isDown), keyCode: Self.commandKey, modifiers: modifiers)
    }

    @Test mutating func eachShortcutOpensItsOwnList() {
        for (key, modifiers, slot) in [(48, 1, ShortcutSlot.apps), (50, 1, .windows), (48, 2, .allWindows)] {
            router.reset()
            let modifiers = KeyModifiers(rawValue: modifiers)
            for extra in [[], .shift] as [KeyModifiers] {
                router.reset()
                let decision = router.decide(press(UInt16(key), modifiers.union(extra)))
                guard case .open(let match, _) = decision.signals.first else {
                    Issue.record("\(slot) didn't open")
                    continue
                }
                #expect(match.slot == slot && match.isBackwards == (extra == .shift) && decision.isWithheld)
            }
        }
    }

    @Test mutating func otherKeysPass() {
        #expect(router.decide(press(tab, [])) == KeyRouter.Decision())
        #expect(router.decide(press(tab, [.command, .control])) == KeyRouter.Decision())
        #expect(router.decide(press(0, .command)) == KeyRouter.Decision())
        #expect(router.decide(release(0)) == KeyRouter.Decision())
        #expect(router.decide(modifier(isDown: true, .command)) == KeyRouter.Decision())
        #expect(router.decide(modifier(isDown: false, [])) == KeyRouter.Decision())
        // A held ⌘Tab after macOS's own switcher had it opens nothing.
        #expect(router.decide(press(tab, isRepeat: true)) == KeyRouter.Decision())
        router.table = ShortcutTable([.apps: ShortcutSlot.apps.standard])
        #expect(router.decide(press(tab, .option)) == KeyRouter.Decision())
    }

    @Test mutating func whileOpenKeysReachOnlyTheSwitcher() {
        #expect(router.decide(press(tab)).signals.count == 1)
        #expect(router.decide(release(tab, .command)).isWithheld)
        let letter = router.decide(press(0))
        #expect(letter.isWithheld)
        #expect(letter.signals == [.press(KeyPress(keyCode: 0, modifiers: .command), session: 1)])
        #expect(router.decide(release(0, .command)).isWithheld)
        // Pressing ⇧ doesn't choose, and the app behind never sees it.
        let shift = router.decide(modifier(isDown: true, [.command, .shift]))
        #expect(shift == KeyRouter.Decision(isWithheld: true))
        #expect(router.decide(modifier(isDown: false, .command)) == KeyRouter.Decision())
    }

    @Test mutating func lettingGoChoosesAndReachesTheAppBehind() {
        _ = router.decide(press(tab))
        let letGo = router.decide(modifier(isDown: false, []))
        #expect(letGo == KeyRouter.Decision(isWithheld: false, signals: [.letGo(session: 1)]))
        #expect(router.mode == .waiting)
        // The key is still down: its repeats and release belong to the switcher.
        #expect(router.decide(press(tab, [], isRepeat: true)) == KeyRouter.Decision(isWithheld: true))
        #expect(router.decide(release(tab)).isWithheld)
        #expect(!router.decide(release(tab)).isWithheld)
        #expect(!router.decide(press(tab, [])).isWithheld)
    }

    @Test mutating func lettingGoOfAnyModifierOfTheShortcutChooses() {
        router.table = ShortcutTable([.apps: SwitcherShortcut(keyCode: 48, modifiers: [.command, .shift])])
        _ = router.decide(press(tab, [.command, .shift]))
        #expect(router.decide(modifier(isDown: false, .command)).signals == [.letGo(session: 1)])
    }

    @Test mutating func aKeyHeldSinceBeforeReachesNobody() {
        #expect(!router.decide(press(0, [])).isWithheld)
        _ = router.decide(press(tab))
        #expect(router.decide(press(0, isRepeat: true)) == KeyRouter.Decision(isWithheld: true))
        #expect(!router.decide(release(0, .command)).isWithheld)
    }

    @Test mutating func aMissedReleaseIsNoticed() {
        _ = router.decide(press(tab))
        let next = router.decide(press(0, []))
        #expect(next.signals == [.letGo(session: 1)] && !next.isWithheld)
        _ = router.decide(press(tab))
        #expect(router.resume(modifiers: .command).isEmpty)
        #expect(router.resume(modifiers: []) == [.letGo(session: 2)])
        #expect(router.resume(modifiers: []).isEmpty)
    }

    @Test mutating func closingEndsOnlyItsOwnSession() {
        _ = router.decide(press(tab))
        _ = router.decide(modifier(isDown: false, []))
        _ = router.decide(press(tab))
        router.close(session: 1)
        #expect(router.mode == .open(session: 2, held: .command))
        router.close(session: 2)
        #expect(router.mode == .waiting)
        #expect(!router.decide(press(0)).isWithheld)
    }

    @Test mutating func keysGaugePressesArePassedOn() {
        var own = press(tab)
        own.isOwn = true
        #expect(router.decide(own) == KeyRouter.Decision())
        _ = router.decide(press(tab))
        #expect(router.decide(own) == KeyRouter.Decision())
    }

    @Test mutating func recordingTakesTheNextShortcut() {
        router.startRecording()
        #expect(router.decide(press(0, [])) == KeyRouter.Decision(isWithheld: true, signals: [.recordingRefused]))
        #expect(router.decide(press(0, .shift)).signals == [.recordingRefused])
        #expect(router.decide(modifier(isDown: true, .command)) == KeyRouter.Decision(isWithheld: true))
        let tabbed = router.decide(press(tab))
        #expect(tabbed.signals == [.recorded(ShortcutSlot.apps.standard)] && tabbed.isWithheld)
        #expect(router.decide(press(tab, isRepeat: true)) == KeyRouter.Decision(isWithheld: true))
        // It goes on until the main thread has saved it, so the same keys don't open anything.
        #expect(router.mode == .recording)
        router.stopRecording()
        #expect(router.decide(release(tab, .command)).isWithheld)
        #expect(!router.decide(press(0, [])).isWithheld)
    }

    @Test mutating func escapeEndsRecordingAtOnce() {
        router.startRecording()
        let escape = router.decide(press(KeyCode.escape, []))
        #expect(escape == KeyRouter.Decision(isWithheld: true, signals: [.recordingEnded]))
        #expect(router.decide(release(KeyCode.escape)).isWithheld)
        #expect(!router.decide(press(0, [])).isWithheld)
        #expect(router.decide(press(tab)).signals.count == 1)
    }
}
