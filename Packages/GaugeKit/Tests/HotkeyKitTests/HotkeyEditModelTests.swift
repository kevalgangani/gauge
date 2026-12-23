import Testing

@testable import HotkeyKit

/// Keeps hotkeys in memory and logs every write.
@MainActor final class FakeHotkeyStore: HotkeyStoring {
    var hotkeys: [String: Hotkey] = [:]
    private(set) var writes: [String] = []

    func hotkey(named name: String) -> Hotkey? {
        hotkeys[name]
    }

    func setHotkey(_ hotkey: Hotkey?, named name: String) {
        hotkeys[name] = hotkey
        writes += [name]
    }
}

/// Pins the Edit Hotkey sheet's draft: nothing changes until Save, and Gauge's own
/// duplicates block Save.
@MainActor
struct HotkeyEditModelTests {
    private let commandK = Hotkey(carbonKeyCode: 40, carbonModifiers: 256)
    private let optionM = Hotkey(carbonKeyCode: 46, carbonModifiers: 2048)

    private func model(_ store: FakeHotkeyStore, onFinish: @escaping @MainActor () -> Void = {}) -> HotkeyEditModel {
        HotkeyEditModel(
            name: "dropdown.cpu", otherNames: ["dropdown.cpu", "dropdown.memory", "dropdown.disk"], store: store,
            onFinish: onFinish)
    }

    @Test func startsFromTheSavedHotkey() {
        let store = FakeHotkeyStore()
        store.hotkeys["dropdown.cpu"] = commandK
        let edit = model(store)
        #expect(edit.draft == commandK)
        #expect(store.writes.isEmpty)
        #expect(!edit.hasChanges)
        #expect(edit.canSave)
    }

    @Test func recordingChangesOnlyTheDraftUntilSave() {
        let store = FakeHotkeyStore()
        store.hotkeys["dropdown.cpu"] = commandK
        var finished = 0
        let edit = model(store) { finished += 1 }
        edit.record(optionM)
        #expect(edit.draft == optionM)
        #expect(edit.hasChanges)
        #expect(store.hotkeys["dropdown.cpu"] == commandK)
        edit.save()
        #expect(store.hotkeys["dropdown.cpu"] == optionM)
        #expect(finished == 1)
    }

    @Test func cancelKeepsThePreviousHotkey() {
        let store = FakeHotkeyStore()
        store.hotkeys["dropdown.cpu"] = commandK
        var finished = 0
        let edit = model(store) { finished += 1 }
        edit.record(optionM)
        edit.cancel()
        #expect(store.hotkeys["dropdown.cpu"] == commandK)
        #expect(store.writes.isEmpty)
        #expect(finished == 1)
    }

    /// The sheet cancels when it disappears, which it also does after Save.
    @Test func cancelAfterSaveDoesNothing() {
        let store = FakeHotkeyStore()
        var finished = 0
        let edit = model(store) { finished += 1 }
        edit.record(optionM)
        edit.save()
        edit.cancel()
        edit.save()
        #expect(edit.isFinished)
        #expect(finished == 1)
        #expect(store.hotkeys["dropdown.cpu"] == optionM)
    }

    @Test func clearEmptiesTheDraftAndSaveRemovesTheHotkey() {
        let store = FakeHotkeyStore()
        store.hotkeys["dropdown.cpu"] = commandK
        let edit = model(store)
        edit.clear()
        #expect(edit.draft == nil)
        #expect(store.hotkeys["dropdown.cpu"] == commandK)
        edit.save()
        #expect(store.hotkeys["dropdown.cpu"] == nil)
    }

    @Test func anotherModulesHotkeyIsADuplicateAndBlocksSave() {
        let store = FakeHotkeyStore()
        store.hotkeys["dropdown.memory"] = optionM
        let edit = model(store)
        edit.record(optionM)
        #expect(edit.conflictingName == "dropdown.memory")
        #expect(!edit.canSave)
        edit.record(commandK)
        #expect(edit.conflictingName == nil)
        #expect(edit.canSave)
    }

    @Test func theModulesOwnHotkeyAndNoHotkeyAreNotDuplicates() {
        let store = FakeHotkeyStore()
        store.hotkeys["dropdown.cpu"] = commandK
        let edit = model(store)
        #expect(edit.conflictingName == nil)
        edit.clear()
        #expect(edit.conflictingName == nil)
    }

    @Test func duplicateLookupFindsTheFirstOtherOwner() {
        let hotkeys = ["a": commandK, "b": optionM, "c": optionM]
        #expect(Hotkey.owner(of: optionM, among: ["a", "b", "c"], except: "a") { hotkeys[$0] } == "b")
        #expect(Hotkey.owner(of: optionM, among: ["a", "b", "c"], except: "b") { hotkeys[$0] } == "c")
        #expect(Hotkey.owner(of: commandK, among: ["a", "b", "c"], except: "a") { hotkeys[$0] } == nil)
    }
}
