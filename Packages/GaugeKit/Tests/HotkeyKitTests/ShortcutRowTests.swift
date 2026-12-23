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

    private func model(onFinish: @escaping @MainActor () -> Void = {}) -> HotkeyEditModel {
        HotkeyEditModel(
            name: "dropdown.cpu", otherNames: ["dropdown.cpu", "dropdown.memory"], store: store,
            onFinish: onFinish, refusalText: { "\($0.displayText) belongs to \($1)" })
    }

    @Test func eachFreeShortcutIsSavedAtOnce() {
        var refreshes = 0
        let model = model { refreshes += 1 }
        model.recordAndSave(commandK)
        #expect(store.hotkeys["dropdown.cpu"] == commandK)
        model.recordAndSave(optionM)
        #expect(store.hotkeys["dropdown.cpu"] == optionM)
        #expect(model.draft == optionM && !model.hasChanges && !model.isFinished)
        // Clearing the field removes the shortcut.
        model.recordAndSave(nil)
        #expect(store.hotkeys["dropdown.cpu"] == nil)
        #expect(refreshes == 3)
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
        #expect(model.draft == commandK)
        #expect(model.refusal == "\(optionM.displayText) belongs to dropdown.memory")

        let control = Hotkey(carbonKeyCode: 46, carbonModifiers: 4096)
        model.recordAndSave(control)
        #expect(model.refusal == nil)
        #expect(store.hotkeys["dropdown.cpu"] == control)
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
    @Test func rendersTheRows() async throws {
        let image = try #require(ViewRenderer.image(of: ShortcutRowSample(), width: 648, isDark: false))
        #expect(image.size.height > 100)
        try await WindowRenderer.write(ShortcutRowSample(), named: "shortcut-rows", width: 648)
    }

    private func waitUntil(_ condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition() {
            guard ContinuousClock.now < deadline else { return false }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return true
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
