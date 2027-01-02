import AppKit
import GaugeTestSupport
import HotkeyKit
import SwiftUI
import Testing

@testable import ClipboardFeature
@testable import Gauge

/// Clipboard's page, and the sheet about its permission.
extension AppPagePicturesTests {
    @Test func clipboard() async throws {
        defer { app.clipboard.isEnabled = false }
        try await write(.clipboard, named: "clipboard-off")
        app.clipboard.isEnabled = true
        DefaultToolHotkeys.setOnce(store: shortcuts, defaults: TestDefaults().defaults, names: hotkeys.names, inUse: [])
        try await write(.clipboard, named: "clipboard-on")
        try await clipboardWithHistory()
    }

    /// The app that runs the tests keeps no history, so this one is made up.
    private func clipboardWithHistory() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "gauge-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ClipStore(directory: folder)
        try await store.open()
        var ids: [Int64] = []
        for text in ["Milk, bread and apples", "See you at eight", "https://example.com"] {
            let form = ClipForm(type: NSPasteboard.PasteboardType.string.rawValue, data: Data(text.utf8))
            ids.append(try await store.save(Copied(kind: .text, text: text, forms: [form], source: ClipSource())).id)
        }
        try await store.setPinned(true, [ids[0]])
        let recorder = Recorder(
            mac: Self.quietMac(), settings: ClipboardSettings(defaults: TestDefaults().defaults), store: store,
            helper: PictureHelper(program: nil))
        let tool = Clipboard(settings: recorder.settings, recorder: recorder, readText: { _ in nil })
        tool.isEnabled = true
        try await write(.clipboard, named: "clipboard-on-whole", height: 1110, clipboard: tool) { window in
            let content = try #require(window.contentView)
            // In the language the picture is in.
            let kept = String(
                localized: LocalizedStringResource(
                    "Pinned or in collections: \(1) items, \("")", bundle: .clipboardFeature))
            #expect(
                await waitUntil {
                    AccessibilityElement(of: content).all.contains { $0.spoken.contains(kept) }
                })
        }
        tool.isEnabled = false
        await recorder.flush()
        await recorder.cleaning?.value
    }

    /// A Mac on which nothing is copied.
    private static func quietMac() -> Mac {
        Mac(
            access: { .allowed }, changeCount: { 0 }, read: { _, _ in .nothing }, readOneForm: { _, _ in false },
            source: { front, _ in front }, frontApp: { ClipSource() }, openPasteboardSettings: {}, playSound: {},
            sleep: { _ in }, every: { _, _, _ in {} },
            write: { _, _ in nil }, frontPID: { nil }, hasAccessibility: { true }, hasSecureInput: { false },
            hasKeyWindow: { false }, modifiersAreDown: { false }, pressPaste: { false })
    }

    /// The sheet about macOS's permission, which this Mac may never ask for, in each of its steps.
    @Test func clipboardAccess() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "gauge-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let settings = ClipboardSettings(defaults: TestDefaults().defaults)
        var access = PasteboardAccess.notAsked
        // Nothing is ever copied, and the sheet stays as long as it takes.
        let mac = Mac(
            access: { access }, changeCount: { 0 }, read: { _, _ in .nothing }, readOneForm: { _, _ in false },
            source: { front, _ in front },
            frontApp: { ClipSource() }, openPasteboardSettings: {}, playSound: {},
            sleep: { _ in try? await Task.sleep(for: .seconds(60)) }, every: { _, _, _ in {} },
            write: { _, _ in nil }, frontPID: { nil }, hasAccessibility: { false }, hasSecureInput: { false },
            hasKeyWindow: { false }, modifiersAreDown: { false }, pressPaste: { false })
        let recorder = Recorder(
            mac: mac, settings: settings, store: ClipStore(directory: folder), helper: PictureHelper(program: nil))
        let tool = Clipboard(settings: settings, recorder: recorder, readText: { _ in nil })
        tool.isEnabled = true
        let setup = try #require(tool.access)
        try await WindowRenderer.write(Color.clear.frame(height: 10), named: "first", width: 10)
        try await WindowRenderer.write(tool.setup, named: "access-1-explaining", width: 440)
        setup.proceed()
        try await WindowRenderer.write(tool.setup, named: "access-1-waiting", width: 440)
        access = .asks
        await recorder.check()
        try await WindowRenderer.write(tool.setup, named: "access-2-allowing", width: 440)
        access = .allowed
        await recorder.check()
        try await WindowRenderer.write(tool.setup, named: "access-3-done", width: 440)
        try await clipboardCannotSave()
        await recorder.flush()
        await recorder.cleaning?.value
    }

    /// macOS allows it, but a file is where the history's folder would be.
    private func clipboardCannotSave() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "gauge-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: file) }
        try Data().write(to: file)
        let settings = ClipboardSettings(defaults: TestDefaults().defaults)
        var access = PasteboardAccess.asks
        let mac = Mac(
            access: { access }, changeCount: { 0 }, read: { _, _ in .nothing }, readOneForm: { _, _ in false },
            source: { front, _ in front }, frontApp: { ClipSource() }, openPasteboardSettings: {}, playSound: {},
            sleep: { _ in }, every: { _, _, _ in {} },
            write: { _, _ in nil }, frontPID: { nil }, hasAccessibility: { false }, hasSecureInput: { false },
            hasKeyWindow: { false }, modifiersAreDown: { false }, pressPaste: { false })
        let store = ClipStore(directory: file.appending(path: "Clipboard"))
        let recorder = Recorder(
            mac: mac, settings: settings, store: store, helper: PictureHelper(program: nil))
        let tool = Clipboard(settings: settings, recorder: recorder, readText: { _ in nil })
        tool.isEnabled = true
        await recorder.cleaning?.value
        access = .allowed
        await recorder.check()
        #expect(tool.access?.step == .cannotSave)
        try await WindowRenderer.write(tool.setup, named: "access-4-cannot-save", width: 440)
        await recorder.flush()
    }
}
