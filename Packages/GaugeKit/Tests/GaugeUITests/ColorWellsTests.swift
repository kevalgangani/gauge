import AppKit
import GaugeCore
import SwiftUI
import Testing

@testable import GaugeUI

/// Pins how the colours of a dropdown stand on its page: under each other, and in one line where that fits.
@Suite @MainActor struct ColorWellsTests {
    /// The room on the Dropdown tab in the narrowest window.
    private static let narrowest: CGFloat = 354

    /// Where the wells are drawn, in the order of `names`.
    private func places(_ names: [String], width: CGFloat = narrowest) -> [CGRect] {
        let wells = names.map {
            DropdownColorWell(id: $0, title: LocalizedStringResource(stringLiteral: $0), defaultColor: .blue)
        }
        let host = NSHostingView(
            rootView: ColorWells(wells) { _ in .constant(nil) }.frame(width: width, alignment: .leading))
        host.frame = CGRect(x: 0, y: 0, width: width, height: host.fittingSize.height)
        host.layoutSubtreeIfNeeded()
        func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
        return all(host).filter { $0 is NSColorWell }.map { $0.convert($0.bounds, to: host) }
            .sorted { ($0.minY.rounded(), $0.minX) < ($1.minY.rounded(), $1.minX) }
    }

    private static let cpu = ["System", "User", "1 min", "5 min", "15 min", "Section titles"]

    /// CPU has the most colours.
    @Test func sixStandInOneLine() {
        let wells = places(Self.cpu)
        #expect(wells.count == 6 && Set(wells.map { $0.midY.rounded() }).count == 1, "\(wells)")
        #expect((wells.last?.maxX ?? .infinity) <= Self.narrowest)
    }

    @Test func aSecondLineStandsUnderTheFirst() throws {
        let wells = places(["System", "Benutzer", "1 Min.", "5 Min.", "15 Min.", "Abschnittstitel"])
        let lines = Dictionary(grouping: wells) { $0.midY.rounded() }.sorted { $0.key < $1.key }.map(\.value)
        try #require(wells.count == 6 && lines.count == 2, "\(wells)")
        for (first, second) in zip(lines[0], lines[1]) { #expect(abs(first.midX - second.midX) < 1) }
        let steps = zip(lines[0].dropFirst(), lines[0]).map { $0.midX - $1.midX }
        #expect((steps.max() ?? 0) - (steps.min() ?? 0) <= 1, "\(steps)")
    }

    /// The size `EvenColumns` takes when it is offered `width`.
    private func size(of cells: Int, offered width: CGFloat) -> CGSize {
        struct Offer: Layout {
            let width: CGFloat
            func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
                subviews[0].sizeThatFits(ProposedViewSize(width: width, height: nil))
            }
            func placeSubviews(
                in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()
            ) {}
        }
        let view = Offer(width: width) {
            EvenColumns(minimum: 48) {
                ForEach(0..<cells, id: \.self) { _ in Color.clear.frame(height: 10) }
            }
        }
        return NSHostingView(rootView: view).fittingSize
    }

    @Test func endlessRoomIsOneLine() {
        #expect(size(of: 6, offered: .infinity) == CGSize(width: 6 * 48 + 5 * 8, height: 10))
    }

    /// The columns share the room, and there are never more of them than colours.
    @Test func thereAreNoEmptyColumns() {
        #expect(EvenColumns(minimum: 48).columns(in: 354, for: 2) == (2, 173))
        #expect(EvenColumns(minimum: 48).columns(in: 354, for: 8).count == 6)
        #expect(size(of: 8, offered: 354) == CGSize(width: 354, height: 30))
    }
}
