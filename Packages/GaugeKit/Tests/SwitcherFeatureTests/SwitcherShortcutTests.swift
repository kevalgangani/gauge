import Carbon.HIToolbox
import CoreGraphics
import Foundation
import Testing

@testable import SwitcherFeature

struct SwitcherShortcutTests {
    @Test func theStoredFormIsExact() throws {
        let data = try #require(ShortcutSlot.apps.standard.data)
        #expect(String(bytes: data, encoding: .utf8) == #"{"keyCode":48,"modifiers":1}"#)
        let every = SwitcherShortcut(keyCode: 0, modifiers: [.command, .option, .control, .shift])
        #expect(String(bytes: try #require(every.data), encoding: .utf8) == #"{"keyCode":0,"modifiers":15}"#)
    }

    @Test(arguments: [
        (ShortcutSlot.apps, 48, 1), (.windows, 50, 1), (.allWindows, 48, 2),
    ])
    func theStandardKeysAreMacOSs(slot: ShortcutSlot, keyCode: UInt16, modifiers: Int) {
        #expect(slot.standard == SwitcherShortcut(keyCode: keyCode, modifiers: KeyModifiers(rawValue: modifiers)))
    }

    @Test(arguments: [
        #"{"keyCode":48,"modifiers":1}"#, #"{"modifiers":1,"keyCode":48}"#,
        #"{"keyCode":48,"modifiers":1,"name":"Tab","extra":[1]}"#, #" { "keyCode" : 48, "modifiers" : 1 } "#,
    ])
    func orderSpacesAndExtraFieldsDoNotMatter(json: String) {
        #expect(SwitcherShortcut(data: Data(json.utf8)) == ShortcutSlot.apps.standard)
    }

    @Test(arguments: [
        "", "{}", "[48,1]", "null", #"{"keyCode":48}"#, #"{"modifiers":1}"#, #"{"keyCode":"48","modifiers":1}"#,
        #"{"keyCode":48.5,"modifiers":1}"#, #"{"keyCode":48,"modifiers":true}"#, #"{"keyCode":null,"modifiers":1}"#,
        #"{"keyCode":-1,"modifiers":1}"#, #"{"keyCode":65536,"modifiers":1}"#, #"{"keyCode":48,"modifiers":16}"#,
        #"{"keyCode":48,"modifiers":-1}"#, #"{"keyCode":48,"modifiers":0}"#, #"{"keyCode":48,"modifiers":8}"#,
        #"{"keyCode":99999999999999999999,"modifiers":1}"#, #"{"keyCode":48,"modifiers":1"#,
    ])
    func whatIsNoShortcutIsAbsent(json: String) {
        #expect(SwitcherShortcut(data: Data(json.utf8)) == nil)
    }

    @Test func everyCombinationSurvivesSaving() {
        for modifiers in 1...15 where modifiers != KeyModifiers.shift.rawValue {
            let shortcut = SwitcherShortcut(keyCode: 12, modifiers: KeyModifiers(rawValue: modifiers))
            #expect(shortcut.data.flatMap(SwitcherShortcut.init(data:)) == shortcut)
        }
    }

    /// Those for Launchpad, Mission Control and Spotlight on Apple's keyboards.
    @MainActor @Test(arguments: [131, 160, 177] as [UInt16])
    func keysOfTheTopRowCanBeUsed(keyCode: UInt16) throws {
        let shortcut = try #require(
            SwitcherShortcut(data: Data(#"{"keyCode":\#(keyCode),"modifiers":4}"#.utf8)))
        #expect(shortcut == SwitcherShortcut(keyCode: keyCode, modifiers: .control))
        #expect(shortcut.data.flatMap(SwitcherShortcut.init(data:)) == shortcut)
        #expect(ShortcutTable([.apps: shortcut]).match(keyCode: keyCode, modifiers: .control)?.slot == .apps)
        #expect(try TestLayout.named("US").text(for: keyCode, shift: false) == nil)
    }

    @MainActor @Test func theyHaveNamesInsteadOfSigns() {
        func text(_ keyCode: UInt16, _ modifiers: KeyModifiers) -> String {
            SwitcherShortcut(keyCode: keyCode, modifiers: modifiers).displayText
        }
        #expect(text(160, .control) == "⌃ Mission Control" && text(131, []) == "Launchpad")
        #expect(text(177, .all) == "⌃⌥⇧⌘ Key 177")
    }

    @Test func modifiersAreReadFromAnEventsFlags() {
        #expect(KeyModifiers([.maskCommand, .maskShift, .maskAlphaShift, .maskSecondaryFn]) == [.command, .shift])
        #expect(KeyModifiers([.maskAlternate, .maskControl]) == [.option, .control])
        #expect(KeyModifiers([]) == [])
        #expect(KeyModifiers([.command, .option]).carbon == cmdKey | optionKey)
        #expect(KeyModifiers([.control, .shift]).carbon == controlKey | shiftKey)
    }

    @MainActor @Test func itReadsAsMenusWriteIt() {
        let text = SwitcherShortcut(keyCode: UInt16(kVK_LeftArrow), modifiers: [.option, .shift]).displayText
        #expect(text.contains("⌥") && text.contains("⇧") && text.contains("←"))
    }
}

struct ShortcutTableTests {
    private let standard = ShortcutTable(
        Dictionary(uniqueKeysWithValues: ShortcutSlot.allCases.map { ($0, $0.standard) }))

    private func match(_ table: ShortcutTable, _ key: UInt16, _ modifiers: KeyModifiers) -> ShortcutTable.Match? {
        table.match(keyCode: key, modifiers: modifiers)
    }

    @Test func eachShortcutHasItsOwnList() {
        #expect(match(standard, 48, .command) == .init(slot: .apps, isBackwards: false))
        #expect(match(standard, 50, .command) == .init(slot: .windows, isBackwards: false))
        #expect(match(standard, 48, .option) == .init(slot: .allWindows, isBackwards: false))
    }

    @Test func shiftStartsFromTheOtherEnd() {
        #expect(match(standard, 48, [.command, .shift]) == .init(slot: .apps, isBackwards: true))
        #expect(match(standard, 50, [.command, .shift]) == .init(slot: .windows, isBackwards: true))
        #expect(match(standard, 48, [.option, .shift]) == .init(slot: .allWindows, isBackwards: true))
    }

    @Test func anyOtherKeyOrModifierIsNoShortcut() {
        #expect(match(standard, 48, []) == nil)
        #expect(match(standard, 48, .shift) == nil)
        #expect(match(standard, 48, .control) == nil)
        #expect(match(standard, 48, [.command, .option]) == nil)
        #expect(match(standard, 48, [.command, .control, .shift]) == nil)
        #expect(match(standard, 49, .command) == nil)
    }

    @Test func oneThatIsOffOpensNothing() {
        let table = ShortcutTable([.apps: ShortcutSlot.apps.standard])
        #expect(match(table, 48, .option) == nil)
        #expect(match(table, 50, .command) == nil)
    }

    @Test func shiftInTheShortcutNeverMeansBackwards() {
        let table = ShortcutTable([.apps: SwitcherShortcut(keyCode: 48, modifiers: [.option, .shift])])
        #expect(match(table, 48, [.option, .shift]) == .init(slot: .apps, isBackwards: false))
        #expect(match(table, 48, .option) == nil)
        #expect(!table.isBackwards(.apps, modifiers: [.option, .shift]))
        #expect(standard.isBackwards(.apps, modifiers: [.command, .shift]))
        #expect(!standard.isBackwards(.apps, modifiers: .command))
    }

    @Test func aShortcutsOwnShiftComesBeforeAnothersBackwards() {
        let table = ShortcutTable([
            .apps: ShortcutSlot.apps.standard, .windows: SwitcherShortcut(keyCode: 48, modifiers: [.command, .shift]),
        ])
        #expect(match(table, 48, [.command, .shift]) == .init(slot: .windows, isBackwards: false))
    }

    @Test func anyKeyThatTypesABacktickCountsOnlyWhileTheKeysAreTheStandardOnes() {
        var table = standard
        table.backtickKeys = [10]
        #expect(match(table, 10, .command) == .init(slot: .windows, isBackwards: false))
        #expect(match(table, 50, .command) == .init(slot: .windows, isBackwards: false))
        var moved = ShortcutTable([.windows: SwitcherShortcut(keyCode: 50, modifiers: .option)])
        moved.backtickKeys = [10]
        #expect(match(moved, 10, .option) == nil)
        #expect(match(moved, 50, .option) != nil)
    }
}
