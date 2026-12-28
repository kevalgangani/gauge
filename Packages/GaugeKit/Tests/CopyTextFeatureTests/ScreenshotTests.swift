import AppKit
import Testing

@testable import CopyTextFeature

/// Pins what macOS is asked for, and how a picture gets to the clipboard.
@MainActor
@Suite struct ScreenshotTests {
    @Test func theUserChoosesAnAreaOrAWindow() {
        #expect(Screenshot.area.arguments == ["-i"])
        #expect(Screenshot.window.arguments == ["-i", "-w"])
    }

    /// A display to the left of the main one starts below zero.
    @Test func theWholeScreenIsTheOneWithThePointer() {
        let bounds = CGRect(x: -1920, y: 40, width: 1920, height: 1080)
        #expect(Screenshot.arguments(forDisplay: bounds) == ["-R-1920,40,1920,1080"])
    }

    @Test func onlyAPictureReplacesTheClipboard() throws {
        let pasteboard = NSPasteboard(name: .init("gauge-tests-\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        pasteboard.setString("before", forType: .string)
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).png")
        #expect(!Screenshot.copy(file, to: pasteboard))
        #expect(pasteboard.string(forType: .string) == "before")

        let bitmap = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: 4, pixelsHigh: 3, bitsPerSample: 8, samplesPerPixel: 4,
                hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        try #require(bitmap.representation(using: .png, properties: [:])).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }
        #expect(Screenshot.copy(file, to: pasteboard))
        #expect(pasteboard.string(forType: .string) == nil)
        #expect(NSImage(pasteboard: pasteboard)?.size == NSSize(width: 4, height: 3))
    }
}
