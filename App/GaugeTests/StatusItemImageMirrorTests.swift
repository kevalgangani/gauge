import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import Gauge

/// Pins when the mirror redraws a status button's image for an appearance change.
///
/// With more than one display, macOS draws each status item again for the other menu bars
/// every time its image changes, and switches the button's appearance while it does. Setting
/// the image in answer to that switch, even to the same one, starts the next redraw, and
/// the app never goes idle.
@MainActor
@Suite(.showsNothing, .serialized)
struct StatusItemImageMirrorTests {
    @Test func appearanceSwitchedAndRestoredKeepsTheImage() async throws {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer { NSStatusBar.system.removeStatusItem(item) }
        let button = try #require(item.button)
        let mirror = StatusItemImageMirror(label: AnyView(Text(verbatim: "42%")), button: button)
        defer { mirror.stop() }
        await Self.drainMainQueue()
        let image = try #require(button.image)

        let original = button.appearance
        nonisolated(unsafe) var imageAssignments = 0
        let observation = button.observe(\.image) { _, _ in imageAssignments += 1 }
        defer { observation.invalidate() }
        button.appearance = Self.opposite(of: button)
        button.appearance = original
        await Self.drainMainQueue()

        #expect(imageAssignments == 0)
        #expect(button.image === image)
    }

    /// A label is drawn again for each reading, also when that shows the same.
    @Test func theSamePictureIsNotSetAgain() async throws {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer { NSStatusBar.system.removeStatusItem(item) }
        let button = try #require(item.button)
        let mirror = StatusItemImageMirror(label: AnyView(Text(verbatim: "42%")), button: button)
        defer { mirror.stop() }
        await Self.drainMainQueue()
        let image = try #require(button.image)
        mirror.setLabel(AnyView(Text(verbatim: "42%")))
        await Self.drainMainQueue()
        #expect(button.image === image)
        mirror.setLabel(AnyView(Text(verbatim: "43%")))
        await Self.drainMainQueue()
        #expect(button.image !== image)
    }

    /// The view that holds the label is invisible, so it has nothing to do for another display's menu bar.
    @Test func theInvisibleViewDoesNotFollowTheAppearance() async throws {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer { NSStatusBar.system.removeStatusItem(item) }
        let button = try #require(item.button)
        let host = StatusItemHostingView(rootView: AnyView(Text(verbatim: "42%")))
        host.show(in: button)
        defer { host.removeFromSuperview() }
        let before = host.effectiveAppearance.name
        for name in [NSAppearance.Name.darkAqua, .aqua] {
            button.appearance = NSAppearance(named: name)
            #expect(host.effectiveAppearance.name == before)
        }
    }

    @Test func lastingAppearanceChangeDrawsANewImage() async throws {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer { NSStatusBar.system.removeStatusItem(item) }
        let button = try #require(item.button)
        let mirror = StatusItemImageMirror(label: AnyView(Text(verbatim: "42%")), button: button)
        defer { mirror.stop() }
        await Self.drainMainQueue()
        let image = try #require(button.image)

        button.appearance = Self.opposite(of: button)
        await Self.drainMainQueue()

        #expect(button.image !== image)
    }

    @Test func drawsTheLabelUprightInItsColorsAtTheScreensScale() async throws {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer { NSStatusBar.system.removeStatusItem(item) }
        let button = try #require(item.button)
        let label = VStack(spacing: 0) {
            Color(.sRGB, red: 1, green: 0, blue: 0).frame(width: 12, height: 5)
            Color(.sRGB, red: 0, green: 0, blue: 1).frame(width: 12, height: 5)
        }
        let mirror = StatusItemImageMirror(label: AnyView(label), button: button)
        defer { mirror.stop() }
        await Self.drainMainQueue()

        let image = try #require(button.image)
        let scale = button.window?.backingScaleFactor ?? 2
        #expect(image.size == NSSize(width: 12, height: 10))
        #expect(!image.isTemplate)
        let pixels = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        #expect(CGFloat(pixels.width) == 12 * scale)
        #expect(CGFloat(pixels.height) == 10 * scale)
        let bitmap = NSBitmapImageRep(cgImage: pixels)
        let top = try #require(bitmap.colorAt(x: 4, y: 1)?.usingColorSpace(.sRGB))
        let bottom = try #require(bitmap.colorAt(x: 4, y: pixels.height - 2)?.usingColorSpace(.sRGB))
        #expect(top.redComponent > 0.95 && top.blueComponent < 0.05)
        #expect(bottom.blueComponent > 0.95 && bottom.redComponent < 0.05)
    }

    /// On a Retina display a label may be half a point wide; laid out at 1x it would be rounded up.
    @Test func laysTheLabelOutForTheScreensScale() throws {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        defer { NSStatusBar.system.removeStatusItem(item) }
        let button = try #require(item.button)
        let mirror = StatusItemImageMirror(label: AnyView(OnePixelWide()), button: button)
        defer { mirror.stop() }

        #expect(try #require(mirror.drawImage(scale: 2)).size.width == 0.5)
        #expect(try #require(mirror.drawImage(scale: 1)).size.width == 1)
    }

    private struct OnePixelWide: View {
        @Environment(\.pixelLength) private var pixelLength

        var body: some View { Color.black.frame(width: pixelLength, height: 10) }
    }

    private static func opposite(of button: NSStatusBarButton) -> NSAppearance? {
        let isDark = button.effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return NSAppearance(named: isDark ? .aqua : .darkAqua)
    }

    /// Lets work already queued on the main queue, and what it queues in turn, run.
    private static func drainMainQueue() async {
        for _ in 0..<5 {
            await withCheckedContinuation { continuation in
                DispatchQueue.main.async { continuation.resume() }
            }
        }
    }
}
