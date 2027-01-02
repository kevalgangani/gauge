import AppKit
import GaugeTestSupport
import KeyboardShortcuts
import SwiftUI
import Testing

@testable import HotkeyKit

/// Pins the shortcut row of Settings: a free shortcut is saved as soon as it is recorded, as
/// often as the user likes, and one that is already used is refused and says by what.
@Suite @MainActor struct ShortcutRowTests {
    private let commandK = Hotkey(carbonKeyCode: 40, carbonModifiers: 256)
    private let optionM = Hotkey(carbonKeyCode: 46, carbonModifiers: 2048)
    private let store = FakeHotkeyStore()

    private func model(onSave: @escaping @MainActor () -> Void = {}) -> HotkeyEditModel {
        HotkeyEditModel(
            name: "dropdown.cpu", otherNames: ["dropdown.cpu", "dropdown.memory"], store: store,
            onSave: onSave, refusalText: { "\($0.displayText) belongs to \($1)" })
    }

    @Test func eachFreeShortcutIsSavedAtOnce() {
        var refreshes = 0
        let model = model { refreshes += 1 }
        model.recordAndSave(commandK)
        #expect(store.hotkeys["dropdown.cpu"] == commandK)
        model.recordAndSave(optionM)
        #expect(store.hotkeys["dropdown.cpu"] == optionM)
        #expect(model.hotkey == optionM)
        // Clearing the field removes the shortcut.
        model.recordAndSave(nil)
        #expect(store.hotkeys["dropdown.cpu"] == nil)
        #expect(refreshes == 3)
    }

    /// As when a tool that is turned on gets its first keys while its page is open.
    @Test func aShortcutSavedElsewhereIsTakenOver() {
        var refreshes = 0
        let model = model { refreshes += 1 }
        store.hotkeys["dropdown.cpu"] = commandK
        model.reload()
        #expect(model.hotkey == commandK)
        #expect(store.writes.isEmpty && refreshes == 0)
    }

    /// What it says belongs to an attempt before the keys changed, or before the other shortcut lost them.
    @Test(arguments: [true, false]) func reloadingClearsAnOldRefusal(isChanged: Bool) {
        store.hotkeys = ["dropdown.memory": optionM]
        let model = model()
        model.recordAndSave(optionM)
        #expect(model.refusal != nil)
        if isChanged { store.hotkeys["dropdown.cpu"] = commandK }
        model.reload()
        #expect(model.refusal == nil)
    }

    @Test func theSameShortcutAgainWritesNothing() {
        store.hotkeys["dropdown.cpu"] = commandK
        let model = model()
        model.recordAndSave(commandK)
        #expect(store.writes.isEmpty)
    }

    @Test func aShortcutAnotherDropdownUsesIsRefusedAndNamesIt() {
        store.hotkeys = ["dropdown.cpu": commandK, "dropdown.memory": optionM]
        var refreshes = 0
        let model = model { refreshes += 1 }
        model.recordAndSave(optionM)
        #expect(store.writes.isEmpty && refreshes == 0)
        #expect(store.hotkeys["dropdown.cpu"] == commandK)
        // The field goes back to the shortcut in use, so it never shows one that does nothing.
        #expect(model.hotkey == commandK)
        #expect(model.refusal == "\(optionM.displayText) belongs to dropdown.memory")

        let control = Hotkey(carbonKeyCode: 46, carbonModifiers: 4096)
        model.recordAndSave(control)
        #expect(model.refusal == nil)
        #expect(store.hotkeys["dropdown.cpu"] == control)
    }

    @Test func duplicateLookupFindsTheFirstOtherOwner() {
        let hotkeys = ["a": commandK, "b": optionM, "c": optionM]
        #expect(Hotkey.owner(of: optionM, among: ["a", "b", "c"], except: "a") { hotkeys[$0] } == "b")
        #expect(Hotkey.owner(of: optionM, among: ["a", "b", "c"], except: "b") { hotkeys[$0] } == "c")
        #expect(Hotkey.owner(of: commandK, among: ["a", "b", "c"], except: "a") { hotkeys[$0] } == nil)
    }

    /// The recorder keeps what was typed in itself, so the row must put the old one back.
    @Test func theFieldShowsTheShortcutInUseAfterARefusal() async throws {
        store.hotkeys = ["dropdown.cpu": commandK, "dropdown.memory": optionM]
        let model = model()
        let row = ShortcutRow(title: "CPU", detail: "Opens this dropdown from any app.", model: model)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 400, height: 200), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Form { row }.formStyle(.grouped))
        window.contentView?.layoutSubtreeIfNeeded()
        let field = try #require(window.contentView?.recorder)
        #expect(field.stringValue == commandK.displayText)

        // What the recorder does when keys are pressed: it takes them, then tells its binding.
        for _ in 0..<2 {
            field.shortcut = optionM.shortcut
            #expect(field.stringValue == optionM.displayText)
            model.recordAndSave(optionM)
            #expect(await waitUntil { field.stringValue == commandK.displayText })
        }
    }

    /// Writes shortcut-rows-{light,dark}.png when GAUGE_RENDER_DIR is set.
    /// The package's field is 130 points wide whatever it says; "Record Shortcut" fits, German doesn't.
    @Test func theFieldIsAsWideAsWhatItSays() {
        let font = NSFont.systemFont(ofSize: NSFont.systemFontSize)
        #expect(HotkeyRecorder.width(for: "Record Shortcut", font: font) == 130)
        let german = "Kurzbefehl aufnehmen"
        let width = HotkeyRecorder.width(for: german, font: font)
        #expect(width >= (german as NSString).size(withAttributes: [.font: font]).width + 16)
        #expect(width > 130)
    }

    @Test func rendersTheRows() async throws {
        let image = try #require(ViewRenderer.image(of: ShortcutRowSample(), width: 648, isDark: false))
        #expect(image.size.height > 100)
        try await WindowRenderer.write(ShortcutRowSample(), named: "shortcut-rows", width: 648)
    }

}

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

extension NSView {
    /// The first shortcut recorder below this view.
    fileprivate var recorder: KeyboardShortcuts.RecorderCocoa? {
        for view in subviews {
            if let match = view as? KeyboardShortcuts.RecorderCocoa ?? view.recorder { return match }
        }
        return nil
    }
}
