import Testing

@testable import GaugeCore

@Suite struct ListOrderTests {
    private let items = ["cpu", "memory", "temperature", "network"]

    // MARK: Arranging

    @Test func withNoSavedOrderTheDefaultOrderIsKept() {
        #expect(ListOrder.arrange(items, id: \.self, savedOrder: []) == items)
    }

    @Test func savedOrderIsFollowed() {
        let saved = ["network", "cpu", "temperature", "memory"]
        #expect(ListOrder.arrange(items, id: \.self, savedOrder: saved) == saved)
    }

    /// An item added after the order was saved, such as a new feature, goes at the end.
    @Test func itemsMissingFromTheSavedOrderFollowInDefaultOrder() {
        let arranged = ListOrder.arrange(items, id: \.self, savedOrder: ["temperature", "cpu"])
        #expect(arranged == ["temperature", "cpu", "memory", "network"])
    }

    /// Saved ids this Mac doesn't have (no battery on a desktop) are skipped, and so are repeats.
    @Test func unknownAndRepeatedSavedIDsAreIgnored() {
        let arranged = ListOrder.arrange(
            items, id: \.self, savedOrder: ["battery", "network", "network", "cpu"])
        #expect(arranged == ["network", "cpu", "memory", "temperature"])
    }

    // MARK: Dragging

    /// A row dragged less than half a row stays; past half, it takes the next place.
    @Test(arguments: [
        (start: 2, offset: 0.0, expected: 2),
        (start: 2, offset: 17.0, expected: 2),
        (start: 2, offset: 19.0, expected: 3),
        (start: 2, offset: -19.0, expected: 1),
        (start: 2, offset: 80.0, expected: 4),
        (start: 1, offset: -500.0, expected: 0),
        (start: 1, offset: 500.0, expected: 6),
    ])
    func dropIndexFollowsTheDraggedDistance(start: Int, offset: Double, expected: Int) {
        let index = ListOrder.dropIndex(
            from: start, offset: offset, heights: Array(repeating: 36, count: 7))
        #expect(index == expected)
    }

    @Test func dropIndexOfAnEmptyListIsZero() {
        #expect(ListOrder.dropIndex(from: 0, offset: 50, heights: []) == 0)
    }

    /// It is half of the row it passes that counts, not half of its own.
    @Test(arguments: [
        (start: 0, offset: 29.0, expected: 0),
        (start: 0, offset: 31.0, expected: 1),
        (start: 0, offset: 69.0, expected: 1),
        (start: 0, offset: 71.0, expected: 2),
        (start: 1, offset: 9.0, expected: 1),
        (start: 1, offset: 11.0, expected: 2),
        (start: 2, offset: -29.0, expected: 2),
        (start: 2, offset: -31.0, expected: 1),
        (start: 2, offset: -71.0, expected: 0),
    ])
    func rowsOfDifferentHeightsArePassedAtTheirMiddle(start: Int, offset: Double, expected: Int) {
        #expect(ListOrder.dropIndex(from: start, offset: offset, heights: [20, 60, 20]) == expected)
    }

    /// An app that quits while its row is dragged leaves a place that isn't there.
    @Test func aPlaceOutsideTheListIsTheNearestInIt() {
        #expect(ListOrder.dropIndex(from: 5, offset: 0, heights: [20, 20]) == 1)
        #expect(ListOrder.dropIndex(from: 0, offset: 0, heights: [0, 0, 20]) == 0)
    }

    @Test func movingToAnIndexPlacesTheItemThere() {
        #expect(ListOrder.moving("cpu", to: 2, in: items) == ["memory", "temperature", "cpu", "network"])
        #expect(ListOrder.moving("network", to: 0, in: items) == ["network", "cpu", "memory", "temperature"])
        #expect(ListOrder.moving("cpu", to: 9, in: items) == ["memory", "temperature", "network", "cpu"])
        #expect(ListOrder.moving("battery", to: 0, in: items) == items)
    }

    /// Those without a row now are an app that quit, a module that is off or a city macOS doesn't know.
    @Test func whatHasNoRowKeepsItsPlace() {
        func moving(_ id: String, to index: Int, listed: [String], in order: [String]) -> [String] {
            ListOrder.moving(id, to: index, listed: listed, in: order)
        }
        #expect(moving("c", to: 0, listed: ["a", "b", "c"], in: ["a", "gone", "b", "c"]) == ["c", "gone", "a", "b"])
        #expect(moving("a", to: 9, listed: ["a", "b"], in: ["gone", "a", "b"]) == ["gone", "b", "a"])
        // Rows that were never arranged.
        #expect(moving("b", to: 0, listed: ["a", "b"], in: []) == ["b", "a"])
        #expect(moving("a", to: 5, listed: ["a", "new"], in: ["a"]) == ["new", "a"])
        #expect(moving("gone", to: 0, listed: ["a", "b"], in: ["a", "gone", "b"]) == ["a", "gone", "b"])
    }
}

@Suite struct ListOrderPlacingTests {
    private let order = ["cpu", "spacer", "memory", "cpu#2", "spacer#2", "spacer#3", "network"]

    @Test func placingBeforeASibling() {
        let placed = ListOrder.placing("new", at: 1, among: ["cpu", "cpu#2"], in: ["cpu", "memory", "cpu#2"])
        #expect(placed == ["cpu", "memory", "new", "cpu#2"])
    }

    @Test func placingPastTheEndGoesRightAfterTheLastSibling() {
        let placed = ListOrder.placing("new", at: 9, among: ["cpu", "cpu#2"], in: ["cpu", "cpu#2", "memory"])
        #expect(placed == ["cpu", "cpu#2", "new", "memory"])
    }

    @Test func placingInAnEmptyGroupGoesAtTheEnd() {
        #expect(ListOrder.placing("new", at: 0, among: [], in: ["cpu", "memory"]) == ["cpu", "memory", "new"])
    }

    @Test func placingAnExistingSiblingMovesIt() {
        let order = ["cpu", "memory", "cpu#2", "cpu#3"]
        let siblings = ["cpu", "cpu#2", "cpu#3"]
        #expect(ListOrder.placing("cpu", at: 2, among: siblings, in: order) == ["memory", "cpu#2", "cpu#3", "cpu"])
        #expect(
            ListOrder.placing("cpu#3", at: 0, among: siblings, in: order) == ["cpu#3", "cpu", "memory", "cpu#2"])
    }
}
