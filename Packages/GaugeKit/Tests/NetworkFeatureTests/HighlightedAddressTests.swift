import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import GaugeUI
@testable import NetworkFeature

@Suite @MainActor struct HighlightedAddressTests {
    /// An open adapter with the pointer on its address.
    private func row(isDark: Bool, _ contrast: ColorSchemeContrast) async throws -> (
        picture: NSBitmapImageRep, row: CGRect
    ) {
        let network = MadeUpNetwork()
        defer { network.store.cleanUp() }
        try await network.read()
        try network.shown("interfaces")
        let selection = DisclosureSelection(openID: "network.interface.en0")
        let view = HostedView(
            network.monitor.detailView.environment(\.disclosureSelection, selection)
                .environment(\._colorSchemeContrast, contrast)
                .background(Color(nsColor: .windowBackgroundColor)))
        view.window.appearance = NSAppearance(named: isDark ? .darkAqua : .aqua)
        _ = try await view.elements()
        func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
        let content = try #require(view.window.contentView)
        let tracker = try #require(all(content).compactMap { $0 as? HoverTracker.TrackingView }.first)
        tracker.onChange(true, tracker)
        try await Task.sleep(for: .milliseconds(300))
        return (try #require(try await view.picture()), tracker.convert(tracker.bounds, to: content))
    }

    /// Its quiet label as well as its value, as in macOS's menus. Set GAUGE_RENDER_DIR for the pictures.
    @Test(arguments: [false, true], [ColorSchemeContrast.standard, .increased])
    func everyTextOnTheHighlightIsWhite(isDark: Bool, contrast: ColorSchemeContrast) async throws {
        let (picture, row) = try await row(isDark: isDark, contrast)
        try ViewRenderer.save(picture, named: "network-highlight-\(contrast)", isDark: isDark)
        /// The whitest place between two points of the row's width.
        func whitest(_ places: Range<Int>) -> CGFloat {
            var most: CGFloat = 0
            for x in places {
                for y in 1..<Int(row.height) * 2 {
                    let color = picture.color(x: row.minX + CGFloat(x) / 2, y: row.minY + CGFloat(y) / 2)
                    guard let color = color?.usingColorSpace(.sRGB) else { continue }
                    most = max(most, min(color.redComponent, color.greenComponent, color.blueComponent))
                }
            }
            return most
        }
        #expect(whitest(0..<100) > 0.95, "the label")
        #expect(whitest(300..<Int(row.width) * 2) > 0.95, "the address")
    }
}
