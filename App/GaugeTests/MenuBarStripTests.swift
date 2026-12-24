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
            #expect(places[own] >= 0 && places[own] + 40 <= Self.width, "\(own): \(places)")
        }
        // It moves no further than that: the others run out at the leading end, like behind the notch.
        #expect(try await places(own: 9)[9] == 160)
        #expect(try await places(own: 6)[9] == 160)
        #expect(try await places(own: 0)[0] == 0)
    }

    @Test func itemsThatFitAreAtTheEndOrInTheMiddle() async throws {
        let end = try await places(own: 0, count: 2)
        #expect(end == [114, 160], "\(end)")
        let middle = try await places(own: nil, count: 2, isCentred: true)
        #expect(middle == [57, 103], "\(middle)")
    }
}
