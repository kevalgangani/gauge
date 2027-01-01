import AppKit
import Testing

@testable import ClipboardFeature

/// Pins the part of the lists that is in sight: where it goes by itself, and how it ends where it hides something.
@MainActor
@Suite struct ListScrollerTests {
    private static func lists(_ names: [String], color: CollectionColor = .mint) -> [ListPicker.Item] {
        names.enumerated().map { ListPicker.Item(filter: .collection(Int64($0)), name: $1, color: color) }
    }

    private static let many = lists((0..<20).map { "Collection \($0)" })

    private func scroller(width: CGFloat = 400) -> ListScroller {
        let scroller = ListScroller()
        scroller.show(Self.many, .collection(0), isMirrored: false)
        scroller.frame.size = CGSize(width: width, height: scroller.fullSize.height)
        scroller.layoutSubtreeIfNeeded()
        return scroller
    }

    private func show(
        _ items: [ListPicker.Item], _ chosen: Int64, in scroller: ListScroller, isMirrored: Bool = false
    ) {
        scroller.show(items, .collection(chosen), isMirrored: isMirrored)
        scroller.layoutSubtreeIfNeeded()
    }

    private func scroll(_ scroller: ListScroller, to place: CGFloat) {
        scroller.scroll(to: CGPoint(x: place, y: 0))
    }

    @Test func itShowsTheChosenOneAlsoWhenOnlyTheControlChanged() {
        let scroller = scroller()
        scroller.control.selectedSegment = 3
        show(Self.many, 0, in: scroller)
        #expect(scroller.control.selectedSegment == 0)
    }

    // MARK: Where it is

    @Test func itStaysWhereTheUserScrolledUntilTheChosenOneMoves() {
        let scroller = scroller()
        scroll(scroller, to: 300)
        // A new color, a new one at the end, and another name behind the chosen one.
        show(Self.lists((0..<20).map { "Collection \($0)" }, color: .pink), 0, in: scroller)
        #expect(scroller.bounds.minX == 300)
        var items = Self.many + [ListPicker.Item(filter: .collection(20), name: "New", color: .mint)]
        show(items, 0, in: scroller)
        items[5] = ListPicker.Item(filter: .collection(5), name: "A much longer name", color: .mint)
        show(items, 0, in: scroller)
        #expect(scroller.bounds.minX == 300)
        // The chosen one comes first and then lies elsewhere.
        items.swapAt(0, 1)
        show(items, 0, in: scroller)
        #expect(scroller.bounds.minX < 100)
        scroll(scroller, to: 300)
        show(items, 20, in: scroller)
        #expect(scroller.bounds.maxX == scroller.documentRect.maxX)
    }

    @Test func fromRightToLeftItStaysToo() {
        let scroller = scroller()
        show(Self.many, 0, in: scroller, isMirrored: true)
        #expect(scroller.bounds.maxX == scroller.documentRect.maxX)
        scroll(scroller, to: scroller.bounds.minX - 300)
        let before = scroller.documentRect.maxX - scroller.bounds.maxX
        show(
            Self.many + [ListPicker.Item(filter: .collection(20), name: "New", color: .mint)], 0, in: scroller,
            isMirrored: true)
        #expect(scroller.documentRect.maxX - scroller.bounds.maxX == before)
    }

    @Test func anotherOrderAndAnotherColorAreShown() {
        let scroller = scroller()
        let names = { (0..<3).map { scroller.control.label(forSegment: $0) } }
        show(Self.lists(["Travel", "Work", "Home"]), 1, in: scroller)
        #expect(names() == ["Travel", "Work", "Home"] && scroller.control.selectedSegment == 1)
        let (image, width) = (scroller.control.image(forSegment: 0)?.tiffRepresentation, scroller.fullSize.width)
        show(Self.lists(["Travel", "Work", "Home"], color: .red), 1, in: scroller)
        #expect(scroller.control.image(forSegment: 0)?.tiffRepresentation != image)
        #expect(scroller.fullSize.width == width && scroller.control.selectedSegment == 1)
        show(Array(Self.lists(["Travel", "Work", "Home"]).reversed()), 1, in: scroller)
        #expect(names() == ["Home", "Work", "Travel"] && scroller.control.selectedSegment == 1)
        show(Array(Self.lists(["Travel", "Work", "Home"]).reversed()), 0, in: scroller)
        #expect(scroller.control.selectedSegment == 2)
    }

    // MARK: Its ends

    /// Only an end that hides something fades.
    @Test func itFadesWhereItHidesSomething() {
        let scroller = scroller()
        #expect(scroller.fadingEnds == [.maxXEdge])
        scroll(scroller, to: 300)
        #expect(scroller.fadingEnds == [.minXEdge, .maxXEdge] && scroller.layer?.mask?.frame == scroller.bounds)
        scroll(scroller, to: scroller.documentRect.maxX - scroller.bounds.width)
        #expect(scroller.fadingEnds == [.minXEdge])
        // The glass has an edge and a shadow around it, which nothing may cut.
        scroller.frame.size.width = scroller.fullSize.width
        scroller.layoutSubtreeIfNeeded()
        #expect(scroller.fadingEnds.isEmpty && scroller.layer?.mask == nil)
    }

    @Test func theChosenOneIsNeverInTheFade() throws {
        let scroller = scroller()
        for index in Self.many.indices {
            show(Self.many, Int64(index), in: scroller)
            let mask = try #require(scroller.layer?.mask)
            #expect(mask.frame == scroller.bounds)
            let chosen = scroller.chosenFrame
            let clear = scroller.bounds.insetBy(dx: ListScroller.fade, dy: 0)
            #expect(chosen.minX >= (scroller.fadingEnds.contains(.minXEdge) ? clear.minX : scroller.bounds.minX))
            #expect(chosen.maxX <= (scroller.fadingEnds.contains(.maxXEdge) ? clear.maxX : scroller.bounds.maxX))
        }
    }
}
