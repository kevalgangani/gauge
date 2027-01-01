import AppKit
import Foundation
import GaugeTestSupport
import Testing

@testable import ClipboardFeature
@testable import CopyTextFeature
@testable import GaugeFeatures

/// Pins that Clipboard gets the texts in its pictures from Copy Text's reader, without Copy Text.
@MainActor
@Suite struct ClipboardTextTests {
    /// This is the function the registry gives to Clipboard. Only the program it starts is made up.
    @Test func itWorksWithCopyTextOff() async throws {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "gauge-clipboard-text-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: folder) }
        let defaults = TestDefaults().defaults
        #expect(!CopyTextSettings(defaults: defaults).isEnabled)
        let program = try program(in: folder)
        let settings = ClipboardSettings(defaults: defaults)
        let store = ClipStore(directory: folder.appending(path: "Clipboard"))
        let tool = Clipboard(
            settings: settings, store: store, isLowPower: { false },
            temporaryFolder: folder.appending(path: "Temporary"),
            readText: { [program] in try await FeatureRegistry.readText(in: $0, program: program) })
        try await store.open()
        let id = try await store.save(try picture()).id
        tool.isEnabled = true
        var text: String?
        for _ in 0..<1_000 where text == nil {
            try await Task.sleep(for: .milliseconds(5))
            text = try await store.clip(id)?.imageText
        }
        #expect(text == "Platform nine\n--read-text-to-search\nlow")
        #expect(try await store.clips(.all, kind: nil, matching: "nine", offset: 0, limit: 1).map(\.id) == [id])
        await tool.flush()
    }

    /// Finds a text in any picture there is, and says how it was started.
    private func program(in folder: URL) throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appending(path: "program")
        let commands = #"""
            #!/bin/sh
            [ -s "$2" ] || exit 1
            [ $(ps -o pri= -p $$) -lt 20 ] && priority=low || priority=high
            line() { printf '{"text":"%s","frame":[[0,%s],[1,0.1]]}' "$1" "$2"; }
            printf '{"lines":[%s,' "$(line 'Platform nine' 0.8)"
            printf '%s,%s],"codes":[]}' "$(line "$1" 0.5)" "$(line $priority 0.2)"
            """#
        try Data(commands.utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
        return file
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
