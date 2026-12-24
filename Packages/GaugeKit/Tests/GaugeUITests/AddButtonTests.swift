import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import GaugeUI

@Suite(.survivesRunLoopStops) @MainActor struct AddButtonTests {
    /// With SwiftUI's link style, which looks the same, VoiceOver says "link".
    @Test func voiceOverCallsItAButton() async throws {
        var presses = 0
        let button = try #require(
            try await HostedView(AddButton(Text(verbatim: "Add Item")) { presses += 1 }).elements().first)
        #expect(button.role == NSAccessibility.Role.button.rawValue && button.spoken == "Add Item")
        button.press()
        #expect(presses == 1)
    }

    /// The accent colour alone reaches 3.3 there: macOS darkens it for white text to stand on. On a light page
    /// that makes it stronger, 7.0.
    @Test func itCanBeReadOnADarkPageWithIncreaseContrast() throws {
        let button = AddButton(Text(verbatim: "Add")) {}.environment(\._colorSchemeContrast, .increased)
        #expect(SymbolContrast.ratio(in: try #require(SymbolContrast.image(of: button, isDark: true))) >= 4.5)
    }

    /// A colour that is set stays as it is when a button can't be used.
    @Test func itIsPalerWhileThereIsNothingToAdd() throws {
        func strength(isDisabled: Bool) throws -> CGFloat {
            let button = AddButton(Text(verbatim: "Add Item")) {}.disabled(isDisabled)
            let image = try #require(ViewRenderer.image(of: button, width: 200, isDark: false))
            let places = (0..<image.pixelsWide).flatMap { x in (0..<image.pixelsHigh).map { (x, $0) } }
            return places.compactMap { image.pixelColor(x: $0.0, y: $0.1)?.alphaComponent }.max() ?? 0
        }
        #expect(try strength(isDisabled: false) > 0.9)
        #expect(try strength(isDisabled: true) < 0.6)
    }
}
