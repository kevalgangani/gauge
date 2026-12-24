import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import Gauge

/// Pins the piece of menu bar at the top of a page: with more items than fit, the page's own is the one
/// that is there whole.
@MainActor
@Suite struct MenuBarStripTests {
    private static let width: CGFloat = 200

    /// Where each of ten items is, 40 points wide each, from the strip's leading edge.
    private func places(own: Int?, count: Int = 10, isCentred: Bool = false) async throws -> [CGFloat] {
        let strip = MenuBarStripFrame(isCentred: isCentred) {
            ForEach(0..<count, id: \.self) { index in
                Color.clear.frame(width: 26, height: 10)
                    .accessibilityElement()
                    .accessibilityLabel(Text(verbatim: "\(index)"))
                    .modifier(MenuBarStripItem(isHighlighted: own.map { $0 == index }))
            }
        }
        let view = HostedView(strip.frame(width: Self.width).frame(width: 320, alignment: .leading))
        let items = try await view.elements()
        #expect(items.map(\.label) == (0..<count).map(String.init))
        // Its content starts 7 points in.
        return items.map { $0.frame.minX - 7 - view.window.frame.minX }
    }

    /// 40 points each and 6 between them make 454.
    @Test func thePagesOwnItemIsWholeWhereverItStands() async throws {
        for own in 0..<10 {
            let places = try await places(own: own)
            // Whole, and clear of the edges where others fade out.
            #expect(places[own] >= (own == 0 ? 0 : MenuBarStripLayout.fade), "\(own): \(places)")
            #expect(places[own] + 40 <= Self.width - (own == 9 ? 0 : MenuBarStripLayout.fade), "\(own): \(places)")
        }
        // It moves no further than that: the others run out at the leading end, like behind the notch.
        #expect(try await places(own: 9)[9] == 160)
        #expect(try await places(own: 7)[9] == 160)
        #expect(try await places(own: 0)[0] == 0)
    }

    /// How strongly a strip of plain bars is drawn at its two edges. In its middle nothing is ever faded.
    private func strength(
        bars: Int, own: Int? = nil, _ direction: LayoutDirection
    ) async throws -> (leading: CGFloat, trailing: CGFloat) {
        let strip = MenuBarStripRow(isCentred: own == nil) {
            ForEach(0..<bars, id: \.self) { index in
                Color.black.frame(width: 60, height: 20)
                    .layoutValue(key: MenuBarStripLayout.IsPagesOwn.self, value: index == own)
            }
        }
        let view = HostedView(
            strip.frame(width: Self.width, height: 24).environment(\.layoutDirection, direction)
                .accessibilityElement().accessibilityLabel(Text(verbatim: "Strip")), width: Self.width)
        let image = try #require(try await view.picture())
        func alpha(_ columns: ClosedRange<Int>) -> CGFloat {
            columns.compactMap { image.color(x: CGFloat($0), y: 12)?.alphaComponent }.max() ?? 0
        }
        #expect(alpha(90...110) > 0.95)
        let (left, right) = (alpha(0...2), alpha(197...199))
        return direction == .leftToRight ? (left, right) : (right, left)
    }

    /// Three bars are 192 points long and four are 258.
    @Test(arguments: [LayoutDirection.leftToRight, .rightToLeft])
    func onlyAnEdgeWhereItemsRunOutFades(direction: LayoutDirection) async throws {
        // All fit: the last one, at the very end, is as strong as the others.
        #expect(try await strength(bars: 3, own: 2, direction).trailing > 0.95)
        // In Welcome the first ones run out.
        let welcome = try await strength(bars: 4, direction)
        #expect(welcome.leading < 0.2 && welcome.trailing > 0.95, "\(welcome)")
        // On the page of the first item, the last ones do.
        let first = try await strength(bars: 4, own: 0, direction)
        #expect(first.leading > 0.95 && first.trailing < 0.2, "\(first)")
    }

    /// They step back behind the page's own, but not so far that nobody can read them.
    @Test func theOtherItemsAreStrongerWithIncreaseContrast() throws {
        func strength(_ contrast: ColorSchemeContrast) throws -> CGFloat {
            let item = Color.black.modifier(MenuBarStripItem(isHighlighted: false))
                .environment(\._colorSchemeContrast, contrast)
            let image = try #require(ViewRenderer.image(of: item, width: 60, isDark: false))
            return try #require(image.color(x: 30, y: 12)).alphaComponent
        }
        #expect(try strength(.standard) < 0.5)
        #expect(try strength(.increased) >= 0.7)
    }

    @Test func itemsThatFitAreAtTheEndOrInTheMiddle() async throws {
        let end = try await places(own: 0, count: 2)
        #expect(end == [114, 160], "\(end)")
        let middle = try await places(own: nil, count: 2, isCentred: true)
        #expect(middle == [57, 103], "\(middle)")
    }
}
