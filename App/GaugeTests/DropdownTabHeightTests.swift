import AppKit
import GaugeCore
import GaugeUI
import SwiftUI
import Testing

@testable import Gauge

/// Pins that the Settings window follows the preview when that is longer than the options beside it,
/// with a dropdown as high as the test wants it.
@Suite(.serialized)
final class DropdownTabHeightTests: ModulePageTests {
    @Test func aSectionThatIsTurnedOnMakesTheWindowGrow() async throws {
        let feature = PageFeature<AlphaID>()
        let customization = customization()
        customization.setShown(false, sectionID: "cores")
        feature.dropdownCustomization = customization
        feature.detailView = AnyView(TwoSections(customization: customization))
        let model = makeModel([feature])
        let sizer = SettingsWindowSizer(mac: .init(reducesMotion: { true }, isMouseDown: { false }))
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
        #expect(await settles { window.contentLayoutRect.height == needed })

        // It stays as it is until the tab is left.
        customization.setShown(false, sectionID: "cores")
        try await Task.sleep(for: .milliseconds(100))
        #expect(window.contentLayoutRect.height == needed)
        model.destination = .module(PageFeature<AlphaID>.id, .menuBar)
        #expect(await settles { window.contentLayoutRect.height == usual })
    }
}

/// A dropdown that is low without its section "cores".
private struct TwoSections: View {
    static let height: CGFloat = 800

    let customization: DropdownCustomization

    var body: some View {
        Color.gray.frame(width: 320, height: customization.isShown("cores") ? Self.height : 100)
    }
}
