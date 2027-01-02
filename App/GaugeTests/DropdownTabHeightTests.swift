import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import Gauge

/// Pins that the Settings window follows the preview when that is longer than the options beside it,
/// with a dropdown as high as the test wants it.
@Suite(.showsNothing, .serialized)
final class DropdownTabHeightTests: ModulePageTests {
    @Test func aSectionThatIsTurnedOnMakesTheWindowGrow() async throws {
        let feature = PageFeature<AlphaID>()
        let customization = customization()
        customization.setShown(false, sectionID: "cores")
        feature.dropdownCustomization = customization
        feature.detailView = AnyView(TwoSections(customization: customization))
        let model = makeModel([feature])
        let clock = SteppedClock()
        let sizer = SettingsWindowSizer(
            mac: .init(reducesMotion: { true }, isMouseDown: { false }, now: { clock.now }))
        let window = page(.dropdown, of: model, sizer: sizer)
        defer { window.close() }
        window.alphaValue = 0
        window.orderFrontRegardless()
        sizer.follow(window)
        let usual = window.contentLayoutRect.height
        try await Task.sleep(for: .milliseconds(100))
        #expect(window.contentLayoutRect.height == usual)

        customization.setShown(true, sectionID: "cores")
        // The preview's margins above and below it, and the dropdown at the preview's scale.
        let needed = 40 + (TwoSections.height * DropdownPreview.width / 320).rounded(.up)
        try #require(needed > usual)
        #expect(await waitUntil { window.contentLayoutRect.height == needed })

        // In its first second a page may still need less than it said. After that the window stays as it is
        // until the tab is left. The sizer waits 0.1 seconds before it does anything.
        clock.ahead = 2
        customization.setShown(false, sectionID: "cores")
        try await Task.sleep(for: .milliseconds(400))
        #expect(window.contentLayoutRect.height == needed)
        model.destination = .module(PageFeature<AlphaID>.id, .menuBar)
        #expect(await waitUntil { window.contentLayoutRect.height == usual })
    }
}

/// The time, which the test can move on.
@MainActor private final class SteppedClock {
    var ahead: TimeInterval = 0
    var now: TimeInterval { ProcessInfo.processInfo.systemUptime + ahead }
}

/// A dropdown that is low without its section "cores".
private struct TwoSections: View {
    static let height: CGFloat = 800

    let customization: DropdownCustomization

    var body: some View {
        Color.gray.frame(width: 320, height: customization.isShown("cores") ? Self.height : 100)
    }
}
