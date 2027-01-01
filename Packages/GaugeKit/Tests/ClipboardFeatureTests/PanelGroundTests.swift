import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import ClipboardFeature

/// Draws the panel over a white, a gray and a black desktop, and measures whether the names of the lists can be read
/// there.
///
/// Only when GAUGE_RENDER_DIR names a folder for the pictures: it takes 7 seconds, and its windows have to be open,
/// beside all screens, to be drawn with glass.
@MainActor
@Suite(.serialized, .enabled(if: ViewRenderer.writes)) struct PanelGroundTests {
    @Test(arguments: [("white", 1.0), ("gray", 0.5), ("black", 0.0)], [false, true])
    func namesCanBeReadOverEveryDesktop(_ desktop: (name: String, white: Double), isDark: Bool) async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.fill()
            await harness.open()
            let window = DesktopWindow.make(
                PanelView(model: harness.model), PanelViewTests.size, over: Color(white: desktop.white))
            defer { window.close() }
            let name = "native-over-\(desktop.name)"
            try await WindowRenderer.write(window, named: name, isDark: isDark)
            let picture = try #require(WindowRenderer.image(of: window))
            let lists = try #require(window.contentView?.first(NSSegmentedControl.self))
            let scale = CGFloat(picture.pixelsWide) / window.frame.width
            let widths = (0..<lists.segmentCount).map { lists.width(forSegment: $0) }
            var start: CGFloat = 0
            for (segment, width) in widths.enumerated() {
                // Inside the gray of the chosen one, and right of the dot.
                let dot: CGFloat = lists.image(forSegment: segment) == nil ? 0 : 18
                let part = CGRect(x: start + 14 + dot, y: 9, width: width - 24 - dot, height: 18)
                start += width
                let frame = lists.convert(part, to: nil)
                let area = CGRect(
                    x: frame.minX * scale, y: (window.frame.height - frame.maxY) * scale, width: frame.width * scale,
                    height: frame.height * scale)
                let contrast = try #require(picture.contrast(in: area))
                #expect(contrast >= 4.5, "\(lists.label(forSegment: segment) ?? ""): \(contrast)")
            }
        }
    }
}

/// A window with a desktop of its own behind the panel.
@MainActor
enum DesktopWindow {
    /// The blur of what is behind a window is only there on a screen. Of what is in the same window macOS blurs it
    /// anywhere, and with the same layers.
    static func make(_ view: some View, _ size: CGSize, over desktop: some View) -> NSWindow {
        let host = NSHostingView(rootView: view.frame(width: size.width, height: size.height).background(desktop))
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = host
        window.setContentSize(size)
        host.layoutSubtreeIfNeeded()
        host.first(NSVisualEffectView.self)?.blendingMode = .withinWindow
        return window
    }
}

extension NSBitmapImageRep {
    /// How the letters in `area` stand out from what is behind them, as WCAG counts it. The ground is the most common
    /// gray, and the letters are what differs most from it.
    func contrast(in area: CGRect) -> Double? {
        var counts = [Int](repeating: 0, count: 256)
        for column in Int(area.minX)..<Int(area.maxX) {
            for row in Int(area.minY)..<Int(area.maxY) {
                guard let color = colorAt(x: column, y: row) else { return nil }
                let gray = 0.2126 * color.redComponent + 0.7152 * color.greenComponent + 0.0722 * color.blueComponent
                counts[Int((gray * 255).rounded())] += 1
            }
        }
        guard let ground = counts.indices.max(by: { counts[$0] < counts[$1] }),
            let letters = counts.indices.filter({ counts[$0] > 0 }).max(by: { abs($0 - ground) < abs($1 - ground) })
        else { return nil }
        func light(_ gray: Int) -> Double {
            let part = Double(gray) / 255
            return part <= 0.04045 ? part / 12.92 : pow((part + 0.055) / 1.055, 2.4)
        }
        let (high, low) = (max(light(ground), light(letters)), min(light(ground), light(letters)))
        return (high + 0.05) / (low + 0.05)
    }
}
