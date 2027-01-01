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

    /// The pointer in the lowest row of a screen can be told as 0. That is still this screen, unless one is below.
    @Test @MainActor func itOpensOnTheScreenWithThePointer() {
        let screens = [frame(0, 0, 1440, 900), frame(1440, 0, 1920, 1080)]
        for y in [0, 1, 500, 1080] { #expect(PanelDesktop.index(of: CGPoint(x: 2000, y: y), in: screens) == 1) }
        #expect(PanelDesktop.index(of: CGPoint(x: 700, y: 0), in: screens) == 0)
        #expect(PanelDesktop.index(of: CGPoint(x: 700, y: 0), in: screens + [frame(0, -800, 1440, 800)]) == 2)
        #expect(PanelDesktop.index(of: CGPoint(x: 700, y: 950), in: screens) == nil)
    }

    /// To the left of the first and lower, with a third below that reaches over half of both.
    @Test @MainActor func itFindsTheScreenInAnyArrangement() {
        let screens = [frame(0, 0, 1440, 900), frame(-1920, -300, 1920, 1080), frame(-800, -1300, 1600, 1000)]
        func index(_ x: CGFloat, _ y: CGFloat) -> Int? { PanelDesktop.index(of: CGPoint(x: x, y: y), in: screens) }
        for y in [-300, -299.5, 0, 780] { #expect(index(-1000, y) == 1) }
        // The third begins here, and has its top row where the second has its very bottom.
        #expect(index(-801, -300) == 1 && index(-800, -300) == 2 && index(-800, -299) == 1)
        #expect(index(-800, -1300) == 2)
        // Below the first is a gap of 300 pt, so its very bottom is its own.
        #expect(index(100, 0) == 0 && index(100, -1) == nil)
    }

    /// The line between two screens belongs to the right one, also in the lowest row.
    @Test @MainActor func theLineBetweenTwoScreensIsTheRightOnes() {
        let screens = [frame(0, 0, 1440, 900), frame(1440, 0, 1920, 1080), frame(-1920, 0, 1920, 1080)]
        for y in [0, 0.5, 1, 500] {
            #expect(PanelDesktop.index(of: CGPoint(x: 1440, y: y), in: screens) == 1)
            #expect(PanelDesktop.index(of: CGPoint(x: 1439.5, y: y), in: screens) == 0)
            #expect(PanelDesktop.index(of: CGPoint(x: 0, y: y), in: screens) == 0)
        }
    }
}
