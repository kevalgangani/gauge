import Testing

@testable import GaugeCore

@Suite struct MenuBarOrderTests {
    private let items = ["cpu", "memory", "temperature", "network"]

    // MARK: Arranging

    @Test func withNoSavedOrderTheDefaultOrderIsKept() {
        #expect(MenuBarOrder.arrange(items, id: \.self, savedOrder: []) == items)
    }

    @Test func savedOrderIsFollowed() {
        let saved = ["network", "cpu", "temperature", "memory"]
        #expect(MenuBarOrder.arrange(items, id: \.self, savedOrder: saved) == saved)
    }

    /// An item added after the order was saved, such as a new feature, goes at the end.
    @Test func itemsMissingFromTheSavedOrderFollowInDefaultOrder() {
        let arranged = MenuBarOrder.arrange(items, id: \.self, savedOrder: ["temperature", "cpu"])
        #expect(arranged == ["temperature", "cpu", "memory", "network"])
    }

    /// Saved ids this Mac doesn't have (no battery on a desktop) are skipped, and so are repeats.
    @Test func unknownAndRepeatedSavedIDsAreIgnored() {
        let arranged = MenuBarOrder.arrange(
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
        let index = MenuBarOrder.dropIndex(
            from: start, offset: offset, heights: Array(repeating: 36, count: 7))
        #expect(index == expected)
    }

    @Test func dropIndexOfAnEmptyListIsZero() {
        #expect(MenuBarOrder.dropIndex(from: 0, offset: 50, heights: []) == 0)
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
        #expect(MenuBarOrder.dropIndex(from: start, offset: offset, heights: [20, 60, 20]) == expected)
    }

    /// An app that quits while its row is dragged leaves a place that isn't there.
    @Test func aPlaceOutsideTheListIsTheNearestInIt() {
        #expect(MenuBarOrder.dropIndex(from: 5, offset: 0, heights: [20, 20]) == 1)
        #expect(MenuBarOrder.dropIndex(from: 0, offset: 0, heights: [0, 0, 20]) == 0)
    }

    @Test func movingToAnIndexPlacesTheItemThere() {
        #expect(MenuBarOrder.moving("cpu", to: 2, in: items) == ["memory", "temperature", "cpu", "network"])
        #expect(MenuBarOrder.moving("network", to: 0, in: items) == ["network", "cpu", "memory", "temperature"])
        #expect(MenuBarOrder.moving("cpu", to: 9, in: items) == ["memory", "temperature", "network", "cpu"])
        #expect(MenuBarOrder.moving("battery", to: 0, in: items) == items)
    }
}

@Suite struct MenuBarOrderPlacingTests {
    private let order = ["cpu", "spacer", "memory", "cpu#2", "spacer#2", "spacer#3", "network"]

    @Test func placingBeforeASibling() {
        let placed = MenuBarOrder.placing("new", at: 1, among: ["cpu", "cpu#2"], in: ["cpu", "memory", "cpu#2"])
        #expect(placed == ["cpu", "memory", "new", "cpu#2"])
    }

    @Test func placingPastTheEndGoesRightAfterTheLastSibling() {
        let placed = MenuBarOrder.placing("new", at: 9, among: ["cpu", "cpu#2"], in: ["cpu", "cpu#2", "memory"])
        #expect(placed == ["cpu", "cpu#2", "new", "memory"])
    }

    @Test func placingInAnEmptyGroupGoesAtTheEnd() {
        #expect(MenuBarOrder.placing("new", at: 0, among: [], in: ["cpu", "memory"]) == ["cpu", "memory", "new"])
    }

    @Test func placingAnExistingSiblingMovesIt() {
        let order = ["cpu", "memory", "cpu#2", "cpu#3"]
        let siblings = ["cpu", "cpu#2", "cpu#3"]
        #expect(MenuBarOrder.placing("cpu", at: 2, among: siblings, in: order) == ["memory", "cpu#2", "cpu#3", "cpu"])
        #expect(
            MenuBarOrder.placing("cpu#3", at: 0, among: siblings, in: order) == ["cpu#3", "cpu", "memory", "cpu#2"])
    }
}
