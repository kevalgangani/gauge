import CoreGraphics
import Testing

@testable import ClipboardFeature

/// Pins which points are the edge that opens the history.
@Suite struct EdgeRuleTests {
    private let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)

    private func full(_ frame: CGRect) -> EdgeDesktop.Screen { EdgeDesktop.Screen(frame: frame, visible: frame) }

    private func isAtEdge(_ point: CGPoint, _ screens: [EdgeDesktop.Screen]) -> Bool {
        guard let screen = EdgeRule.screen(withLowestRowAt: point, in: screens) else { return false }
        return EdgeRule.isAtEdge(point, screen: screen.frame, dock: nil)
    }

    /// The lowest row can be told as 0, as 1, or as something between on a Retina screen.
    @Test(arguments: [(0, true), (0.5, true), (1, true), (1.5, false), (2, false), (-1, false)])
    func onlyTheLowestRowIsTheEdge(y: CGFloat, isAtEdge: Bool) {
        #expect(EdgeRule.isAtEdge(CGPoint(x: 700, y: y), screen: screen, dock: nil) == isAtEdge)
        let other = screen.offsetBy(dx: -1440, dy: -300)
        #expect(EdgeRule.isAtEdge(CGPoint(x: -700, y: y - 300), screen: other, dock: nil) == isAtEdge)
    }

    /// At each end 20 pt are left to the corners, which can lock the Mac.
    @Test(arguments: [(-1, false), (0, false), (19.5, false), (20, true), (1419.5, true), (1420, false), (1440, false)])
    func theCornersAreNoEdge(x: CGFloat, isAtEdge: Bool) {
        #expect(EdgeRule.isAtEdge(CGPoint(x: x, y: 0), screen: screen, dock: nil) == isAtEdge)
    }

    @Test(arguments: [(199, true), (200, false), (700, false), (1199, false), (1200, true)])
    func theDocksAreaIsNoEdge(x: CGFloat, isAtEdge: Bool) {
        let dock = CGRect(x: 200, y: 0, width: 1000, height: 80)
        #expect(EdgeRule.isAtEdge(CGPoint(x: x, y: 1), screen: screen, dock: dock) == isAtEdge)
    }

    @Test func onlyAHiddenDockAtTheBottomMakesItImpossible() {
        #expect(!EdgeRule.isPossible(dockAutohides: true, dockIsAtBottom: true))
        #expect(EdgeRule.isPossible(dockAutohides: true, dockIsAtBottom: false))
        #expect(EdgeRule.isPossible(dockAutohides: false, dockIsAtBottom: true))
        #expect(EdgeRule.isPossible(dockAutohides: false, dockIsAtBottom: false))
    }

    /// Without its settings, all but a tenth at each side counts as the Dock's.
    @Test func aDockNobodyCanReadTakesTheMiddleOfItsScreen() {
        let visible = CGRect(x: 1000, y: 80, width: 1000, height: 790)
        let screen = EdgeDesktop.Screen(frame: CGRect(x: 1000, y: 0, width: 1000, height: 900), visible: visible)
        #expect(EdgeRule.dockArea(on: screen) == CGRect(x: 1100, y: 0, width: 800, height: 80))
    }

    /// At the side, or on another screen.
    @Test func withoutADockAtTheBottomNothingIsTaken() {
        let visible = CGRect(x: 80, y: 0, width: 1360, height: 870)
        #expect(EdgeRule.dockArea(on: EdgeDesktop.Screen(frame: screen, visible: visible)) == nil)
    }

    /// The second screen is below the right half of the first.
    @Test func whereAnotherScreenIsBelowThereIsNoEdge() {
        let screens = [full(screen), full(CGRect(x: 720, y: -1000, width: 1600, height: 1000))]
        #expect(isAtEdge(CGPoint(x: 719, y: 0), screens))
        for y in [0, 0.5, 1] { #expect(!isAtEdge(CGPoint(x: 720, y: y), screens)) }
        #expect(isAtEdge(CGPoint(x: 740, y: -1000), screens))
    }

    @Test func aScreenBesideItTakesNoEdge() {
        let screens = [full(screen), full(CGRect(x: 1440, y: -200, width: 1600, height: 1000))]
        #expect(isAtEdge(CGPoint(x: 1419, y: 0), screens))
        #expect(isAtEdge(CGPoint(x: 1460, y: -200), screens))
        #expect(!isAtEdge(CGPoint(x: 1460, y: 0), screens))
    }
}
