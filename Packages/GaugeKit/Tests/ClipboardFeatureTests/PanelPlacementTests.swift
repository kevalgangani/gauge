import CoreGraphics
import Testing

@testable import ClipboardFeature

/// Pins where the panel lies.
@Suite struct PanelPlacementTests {
    private func frame(_ x: CGFloat, _ y: CGFloat, _ width: CGFloat, _ height: CGFloat) -> CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }

    @Test func itLiesAlongTheBottomAboveTheDock() {
        #expect(PanelPlacement.frame(in: frame(0, 80, 1440, 790)) == frame(14, 94, 1412, 338))
    }

    @Test func onALowScreenItStillFits() {
        #expect(PanelPlacement.frame(in: frame(0, 0, 1440, 300)) == frame(14, 14, 1412, 272))
    }

    /// A display to the left of the first, or below it.
    @Test func itLiesOnAnyDisplay() {
        #expect(PanelPlacement.frame(in: frame(-1920, -400, 1920, 1055)) == frame(-1906, -386, 1892, 338))
    }
}
