import Foundation
import Testing

@testable import SwitcherFeature

struct SpacePlaceTests {
    /// Two displays with their own Spaces: 1 to 4 with 3 showing, and 10 to 11 with 10 showing.
    private func twoDisplays() throws -> SpaceTopology {
        func display(_ name: String, spaces: ClosedRange<Int>, current: Int) -> [String: Any] {
            [
                "Display Identifier": name, "Current Space": ["id64": NSNumber(value: current)],
                "Spaces": spaces.map { ["id64": NSNumber(value: $0), "type": NSNumber(value: 0)] },
            ]
        }
        return try #require(
            SpaceTopology(managedDisplaySpaces: [
                display("A", spaces: 1...4, current: 3), display("B", spaces: 10...11, current: 10),
            ]))
    }

    @Test func stepsAreCountedOnTheSpacesOwnDisplay() throws {
        let topology = try twoDisplays()
        #expect(topology.steps(to: 1) == -2)
        #expect(topology.steps(to: 4) == 1)
        #expect(topology.steps(to: 11) == 1)
        #expect(topology.steps(to: 10) == nil)
        #expect(topology.steps(to: 99) == nil)
    }

    @Test func aWindowIsAtTheNearestOfItsSpaces() throws {
        let topology = try twoDisplays()
        #expect(topology.place(of: [1, 4]) == .away(1))
        #expect(topology.place(of: [1, 10]) == .showing)
        #expect(topology.place(of: []) == .unknown)
        #expect(topology.place(of: [99]) == .unknown)
    }

    @Test func spaceShortcutsReachOnlyTheDisplayWithThePointer() throws {
        let topology = try twoDisplays()
        #expect(topology.shortcutsReach([11], pointerDisplay: "B"))
        #expect(!topology.shortcutsReach([11], pointerDisplay: "A"))
        #expect(!topology.shortcutsReach([11], pointerDisplay: nil))
        let one: [[String: Any]] = [
            ["Display Identifier": "Main", "Spaces": [["id64": NSNumber(value: 1)], ["id64": NSNumber(value: 2)]]]
        ]
        let shared = try #require(SpaceTopology(managedDisplaySpaces: one))
        #expect(shared.shortcutsReach([2], pointerDisplay: "A"))
    }
}
