import AppKit
import Foundation
import GaugeTestSupport
import Testing

@testable import ClipboardFeature
@testable import CopyTextFeature

/// Pins that Clipboard gets the texts in its pictures from Copy Text's reader, without Copy Text.
@MainActor
@Suite struct ClipboardTextTests {
    /// The reader is asked as the registry does it, with no tool in between. Only the process is made up.
    @Test func itWorksWithCopyTextOff() async throws {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "gauge-clipboard-text-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let defaults = TestDefaults().defaults
        #expect(!CopyTextSettings(defaults: defaults).isEnabled)
        let settings = ClipboardSettings(defaults: defaults)
        let store = ClipStore(directory: folder.appending(path: "Clipboard"))
        let tool = Clipboard(
            settings: settings, store: store, isLowPower: { false },
            temporaryFolder: folder.appending(path: "Temporary"),
            readText: { file in
                await TextReadingHelper.text(in: file) { _ in
                    ReadText(lines: [ReadText.Line(text: "Platform nine", frame: .zero)], codes: [])
                }
            })
        try await store.open()
        let id = try await store.save(try picture()).id
        tool.isEnabled = true
        var text: String?
        for _ in 0..<1_000 where text == nil {
            try await Task.sleep(for: .milliseconds(5))
            text = try await store.clip(id)?.imageText
        }
        #expect(text == "Platform nine")
        #expect(try await store.clips(.all, kind: nil, matching: "nine", offset: 0, limit: 1).map(\.id) == [id])
        await tool.flush()
    }

    private func picture() throws -> Copied {
        let image = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 40, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        let data = try #require(image.representation(using: .png, properties: [:]))
        let form = ClipForm(type: NSPasteboard.PasteboardType.png.rawValue, data: data)
        return Copied(kind: .image, text: "", forms: [form], source: ClipSource())
    }
}
