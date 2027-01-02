import AppKit
import GaugeTestSupport
import Testing

@testable import GaugeUI

/// Pure geometry: no windows.
@Suite(.showsNothing) struct HoverPopoverPlacementTests {
    private let screen = CGRect(x: 0, y: 0, width: 1_000, height: 800)

    @Test func prefersTheRightWhenThereIsRoom() {
        let dropdown = CGRect(x: 400, y: 200, width: 320, height: 500)
        #expect(HoverPopoverPlacement.edge(width: 120, dropdown: dropdown, screen: screen) == .maxX)
    }

    @Test func fallsBackToTheLeftWhenTheRightHasNoRoom() {
        let dropdown = CGRect(x: 600, y: 200, width: 320, height: 500)
        #expect(HoverPopoverPlacement.edge(width: 120, dropdown: dropdown, screen: screen) == .minX)
    }

    /// Neither side fits: the side with more room, so the popover never covers the dropdown.
    @Test func whenNeitherSideFitsTakesTheSideWithMoreRoom() {
        let narrow = CGRect(x: 0, y: 0, width: 900, height: 800)
        let leftish = CGRect(x: 250, y: 200, width: 320, height: 500)
        let rightish = CGRect(x: 350, y: 200, width: 320, height: 500)
        #expect(HoverPopoverPlacement.edge(width: 460, dropdown: leftish, screen: narrow) == .maxX)
        #expect(HoverPopoverPlacement.edge(width: 460, dropdown: rightish, screen: narrow) == .minX)
    }

    /// NSPopover draws its arrow tip beyond the rect it points at, so the rect is inset on each
    /// side by that much (measured: 2 pt on the left, 1 pt on the right): the tip lands on the
    /// dropdown's outline, neither short of it nor inside it.
    @Test func pointsJustInsideTheDropdownsEdgesLevelWithTheAnchor() {
        let content = CGRect(x: 0, y: 0, width: 320, height: 600)
        let anchor = CGRect(x: 21, y: 334, width: 278, height: 16)
        #expect(HoverPopoverPlacement.leftArrowTipInset == 2)
        #expect(HoverPopoverPlacement.rightArrowTipInset == 1)
        let rect = HoverPopoverPlacement.positioningRect(anchor: anchor, content: content)
        #expect(rect.minX == content.minX + HoverPopoverPlacement.leftArrowTipInset)
        #expect(rect.maxX == content.maxX - HoverPopoverPlacement.rightArrowTipInset)
        #expect(rect.midY == anchor.midY && rect.height == anchor.height)
    }
}
