import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import ClipboardFeature

/// Draws the queue's window in all its states, and measures whether its texts can be read over every desktop.
///
/// Only when GAUGE_RENDER_DIR names a folder for the pictures. Its windows are open then, beside all screens. Other
/// suites make every window look like the active one. So they look as on a screen only if this suite runs alone.
@MainActor
@Suite(.serialized, .survivesRunLoopStops, .enabled(if: ViewRenderer.writes)) struct QueuePictureTests {
    typealias Harness = QueueHarness

    private static let several: [Copied] = [
        Clips.text("Window seat, and the quiet car if there is one left"),
        Clips.text("https://example.com/destinations/spring"), drawing(), Clips.text("#1F9D8A"),
        Clips.secret("made-up"),
    ]

    @Test func states() async throws {
        let several = Self.several
        try await draw("empty", [])
        try await draw("several", several)
        try await draw("long", several + (1...9).map { Clips.text("Stop \($0) of the walk") })
        try await draw("no-accessibility", several) {
            $0.mac.hasAccessibility = false
            $0.mac.fire(2)
        }
        let gone = try await Clips.withFiles(["Packing list.pdf"]) { try Clips.files($0) }
        // Pasting the one below it finds that out.
        try await draw("missing", [gone, Clips.text("Ferry times")] + several) { await $0.queue.pasteNext() }
        let share = try await Clips.withFiles(["Tickets.pdf"]) { try Clips.files($0) }
        let hang = Hang()
        defer { hang.letGo() }
        try await draw("silent-disk", [share] + several) {
            $0.mac.passesDiskTime = true
            $0.queue.files.find = { content, _ in await hang.wait(for: content) }
            await $0.queue.pasteNext()
        }
        try await draw("looking-for-files", [share] + several) {
            $0.queue.searched = [try $0.entry(0).id]
        }
    }

    /// The button of a row, and the rows under the title.
    @Test func underThePointerAndScrolled() async throws {
        try await draw("hover", Self.several) { _ in
        } last: { panel in
            try QueueRowTests.movePointer(to: CGPoint(x: 120, y: 170), in: panel, entering: true)
        }
        try await draw("scrolled", Self.several + (1...9).map { Clips.text("Stop \($0) of the walk") }) { _ in
        } last: { panel in
            let rows = try #require(panel.contentView?.first(NSScrollView.self))
            rows.contentView.scroll(to: CGPoint(x: 0, y: 52))
            rows.reflectScrolledClipView(rows.contentView)
        }
    }

    /// With Reduce Transparency and with Increase Contrast, and over desktops of its own, whose blur can be drawn.
    @Test(arguments: [("white", 1.0), ("gray", 0.5), ("black", 0.0)], [false, true])
    func itsTextsCanBeRead(over desktop: (name: String, white: Double), isDark: Bool) async throws {
        try await Harness.run { harness async throws in
            for look in ["glass", "solid", "contrast"] {
                harness.queue.clear()
                let gone = try await Clips.withFiles(["Packing list.pdf"]) { try Clips.files($0) }
                try await harness.add(gone, Clips.text("Window seat"), Clips.text("Ferry times"))
                harness.queue.missing = [try harness.entry(0).id]
                let box = QueueBox(queue: harness.queue)
                    .environment(\._accessibilityReduceTransparency, look == "solid")
                    .environment(\._colorSchemeContrast, look == "contrast" ? .increased : .standard)
                let panel = Self.panel(box, of: harness.queue, over: Color(white: desktop.white))
                defer { panel.close() }
                let name = "queue-over-\(desktop.name)-\(look)"
                try await WindowRenderer.write(panel, named: name, isDark: isDark, isActive: false)
                let picture = try #require(WindowRenderer.image(of: panel))
                // From the top left, in points.
                let texts = [
                    ("number of items", CGRect(x: 240, y: 4, width: 20, height: 16)),
                    ("number of a row", CGRect(x: 16, y: 32, width: 16, height: 18)),
                    ("what is gone", CGRect(x: 66, y: 27, width: 90, height: 14)),
                    ("why", CGRect(x: 66, y: 43, width: 80, height: 12)),
                    ("number of the next", CGRect(x: 16, y: 66, width: 14, height: 18)),
                    ("the next", CGRect(x: 66, y: 66, width: 70, height: 18)),
                    ("another", CGRect(x: 66, y: 100, width: 70, height: 18)),
                ]
                for (text, place) in texts {
                    let contrast = try #require(
                        picture.contrast(in: place.applying(CGAffineTransform(scaleX: 2, y: 2))))
                    #expect(contrast >= 4.5, "\(name) \(isDark): \(text) \(contrast)")
                }
                let title = picture.contrast(in: CGRect(x: 180, y: 8, width: 180, height: 32)) ?? 0
                print("The title, which macOS draws: \(name) \(isDark ? "dark" : "light") \(title)")
            }
        }
    }

    /// A utility panel of the system with nothing of Gauge, to be put beside the others. It isn't shown: macOS would
    /// move it onto a screen.
    @Test func aUtilityPanelOfTheSystem() throws {
        for isDark in [false, true] {
            let panel = NSPanel(
                contentRect: CGRect(x: 0, y: 0, width: 272, height: 120),
                styleMask: [.titled, .closable, .utilityWindow, .nonactivatingPanel], backing: .buffered, defer: true)
            panel.isReleasedWhenClosed = false
            panel.title = "Utility Panel"
            panel.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
            defer { panel.close() }
            let frame = try #require(panel.contentView?.superview)
            frame.layoutSubtreeIfNeeded()
            try ViewRenderer.save(ViewRenderer.image(of: frame), named: "queue-system-panel", isDark: isDark)
        }
    }

    // MARK: Drawing

    private func draw(
        _ name: String, _ items: [Copied], prepare: (Harness) async throws -> Void = { _ in },
        last: (QueuePanel) throws -> Void = { _ in }
    ) async throws {
        try await Harness.run { harness async throws in
            harness.queue.isOpen = true
            for item in items { try await harness.add(item) }
            try await prepare(harness)
            #expect(await waitUntil { harness.tool.queueBox?.panel?.contentView != nil })
            try await Task.sleep(for: .milliseconds(100))
            let panel = try #require(harness.tool.queueBox?.panel)
            // Its own setting would leave it out of the picture.
            harness.panel.settings.hidesFromCapture = false
            #expect(await waitUntil { panel.sharingType == .readOnly })
            for isDark in [false, true] {
                try await WindowRenderer.write(panel, named: "queue-\(name)", isDark: isDark, isActive: false)
                try last(panel)
                try await Task.sleep(for: .milliseconds(300))
                try ViewRenderer.save(WindowRenderer.image(of: panel), named: "queue-\(name)", isDark: isDark)
            }
            panel.orderOut(nil)
        }
    }

    /// The window with `box` over a desktop of its own. What is in the same window is blurred anywhere, and with the
    /// same layers.
    private static func panel(
        _ box: some View, of queue: PasteQueue, over desktop: some View
    ) -> QueuePanel {
        let panel = QueuePanel()
        let room = CGSize(width: QueuePanel.width, height: 400)
        let height = NSHostingController(rootView: box).sizeThatFits(in: room).height + QueuePanel.titleHeight
        let host = NSHostingView(rootView: box.background { desktop.ignoresSafeArea() })
        host.sizingOptions = []
        panel.contentView = host
        panel.setContentSize(CGSize(width: QueuePanel.width, height: height))
        panel.addTitlebarAccessoryViewController(QueueCount.beside(queue))
        host.layoutSubtreeIfNeeded()
        host.first(NSVisualEffectView.self)?.blendingMode = .withinWindow
        return panel
    }

    /// A made-up picture: hills before an evening sky.
    private static func drawing() -> Copied {
        let image = NSImage(size: NSSize(width: 300, height: 200), flipped: false) { rect in
            NSGradient(starting: .systemOrange, ending: .systemIndigo)?.draw(in: rect, angle: 90)
            NSColor.systemGreen.setFill()
            NSBezierPath(ovalIn: NSRect(x: -60, y: -110, width: 420, height: 200)).fill()
            return true
        }
        let data = image.tiffRepresentation.flatMap(NSBitmapImageRep.init(data:))?
            .representation(using: .png, properties: [:])
        let form = ClipForm(type: NSPasteboard.PasteboardType.png.rawValue, data: data ?? Data())
        return Copied(kind: .image, text: "", forms: [form], source: ClipSource())
    }
}
