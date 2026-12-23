import Foundation
import Testing

@testable import SwitcherFeature

struct SpaceTopologyTests {
    /// One display as the window server describes it, with the fields Gauge doesn't read.
    private func display(_ name: String, current: Int?, spaces: [(id: Int, type: Int)]) -> [String: Any] {
        var display: [String: Any] = [
            "Display Identifier": name,
            "Spaces": spaces.map {
                ["id64": NSNumber(value: $0.id), "ManagedSpaceID": $0.id, "type": $0.type, "uuid": "x"] as [String: Any]
            },
        ]
        if let current { display["Current Space"] = ["id64": NSNumber(value: current), "type": 0] }
        return display
    }

    @Test func oneDisplayWithAFullscreenApp() throws {
        let topology = try #require(
            SpaceTopology(managedDisplaySpaces: [display("Main", current: 5, spaces: [(5, 0), (43, 4), (6, 0)])]))
        #expect(topology.displays == [.init(identifier: "Main", spaces: [5, 43, 6], current: 5)])
        #expect(topology.visible == [5])
        #expect(topology.fullscreen == [43])
    }

    @Test func twoDisplaysEachShowASpace() throws {
        let topology = try #require(
            SpaceTopology(managedDisplaySpaces: [
                display("A", current: 6, spaces: [(5, 0), (6, 0)]), display("B", current: 31, spaces: [(31, 4)]),
            ]))
        #expect(topology.displays.map(\.identifier) == ["A", "B"])
        #expect(topology.visible == [6, 31])
        #expect(topology.fullscreen == [31])
    }

    @Test func nothingUsefulIsNoTopology() {
        #expect(SpaceTopology(managedDisplaySpaces: nil) == nil)
        #expect(SpaceTopology(managedDisplaySpaces: []) == nil)
        #expect(SpaceTopology(managedDisplaySpaces: [["Spaces": [["id64": NSNumber(value: 1)]]]]) == nil)
        #expect(SpaceTopology(managedDisplaySpaces: [["Display Identifier": "Main", "Spaces": "none"]]) == nil)
    }

    @Test func partsThatCannotBeReadAreSkipped() throws {
        var damaged = display("Main", current: nil, spaces: [(1, 0)])
        damaged["Spaces"] = [["id64": NSNumber(value: 1)], ["type": 0], ["id64": "two"]] as [[String: Any]]
        let topology = try #require(SpaceTopology(managedDisplaySpaces: [damaged]))
        #expect(topology.displays == [.init(identifier: "Main", spaces: [1], current: nil)])
        #expect(topology.visible.isEmpty)
    }

    @Test func thisMacsSpacesCanBeRead() throws {
        // A Mac nobody is logged in to at the screen, as in CI, may have none.
        guard let spaces = WindowServer.managedDisplaySpaces(), !spaces.isEmpty else { return }
        let topology = try #require(SpaceTopology(managedDisplaySpaces: spaces))
        #expect(topology.visible.isSubset(of: topology.displays.flatMap(\.spaces)))
    }
}
