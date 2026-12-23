import CoreGraphics
import Foundation
import Testing

@testable import SwitcherFeature

/// Pins which surfaces are windows, how Spaces are read and how use order is kept.
struct WindowRulesTests {
    private func verdict(
        role: String? = "AXWindow", subrole: String?, minimized: Bool = false, canMinimize: Bool = false,
        normal: Bool = true, fills: Bool = false, timedOut: Bool = false
    ) -> WindowRules.Verdict {
        let reading = AXWindowReading(
            role: role, subrole: subrole, isMinimized: minimized, canMinimize: canMinimize, timedOut: timedOut)
        return WindowRules.verdict(reading, isNormalLevel: normal, fillsScreen: fills)
    }

    @Test func standardWindowsCountAndPanelsDont() {
        #expect(verdict(subrole: "AXStandardWindow") == .window)
        #expect(verdict(subrole: "AXSystemDialog") == .notWindow)
        #expect(verdict(role: "AXSheet", subrole: nil) == .notWindow)
        #expect(verdict(subrole: nil) == .window)
    }

    @Test func dialogsCountOnlyWhenTheyCanBeMinimized() {
        #expect(verdict(subrole: "AXDialog", canMinimize: true) == .window)
        #expect(verdict(subrole: "AXDialog") == .notWindow)
        #expect(verdict(subrole: "AXDialog", canMinimize: true, normal: false) == .notWindow)
    }

    @Test func customWindowsAndPlayers() {
        #expect(verdict(subrole: "AXUnknown") == .window)
        #expect(verdict(subrole: "AXUnknown", normal: false) == .notWindow)
        #expect(verdict(subrole: "AXFloatingWindow") == .notWindow)
        #expect(verdict(subrole: "AXFloatingWindow", normal: false, fills: true) == .window)
    }

    @Test func minimizedAndUnansweredWindows() {
        #expect(verdict(subrole: "AXDialog", minimized: true) == .window)
        #expect(verdict(subrole: nil, timedOut: true) == .unanswered)
        #expect(WindowRules.isLargeEnough(CGSize(width: 80, height: 60)))
        #expect(!WindowRules.isLargeEnough(CGSize(width: 300, height: 20)))
    }

    @Test func aGameOwnsTheDisplayWhenItCoversItAboveOrdinaryWindows() {
        let display = CGRect(x: 0, y: 0, width: 1512, height: 982)
        #expect(
            WindowRules.ownsDisplay(windows: [ScreenWindow(layer: 25, alpha: 1, bounds: display)], displays: [display]))
        #expect(
            !WindowRules.ownsDisplay(windows: [ScreenWindow(layer: 0, alpha: 1, bounds: display)], displays: [display]))
        #expect(
            !WindowRules.ownsDisplay(
                windows: [ScreenWindow(layer: 500, alpha: 1, bounds: display)], displays: [display]))
        let small = CGRect(x: 0, y: 0, width: 400, height: 300)
        #expect(
            !WindowRules.ownsDisplay(windows: [ScreenWindow(layer: 25, alpha: 1, bounds: small)], displays: [display]))
    }

    @Test func spacesAreReadFromTheWindowServersDescription() throws {
        let display: [String: Any] = [
            "Display Identifier": "Main",
            "Current Space": ["id64": NSNumber(value: 2)],
            "Spaces": [
                ["id64": NSNumber(value: 1), "type": NSNumber(value: 0)],
                ["id64": NSNumber(value: 2), "type": NSNumber(value: 0)],
                ["id64": NSNumber(value: 3), "type": NSNumber(value: 4)],
            ],
        ]
        let description = [display]
        let topology = try #require(SpaceTopology(managedDisplaySpaces: description))
        #expect(topology.visible == [2])
        #expect(topology.fullscreen == [3])
        #expect(topology.isOnHiddenSpace([1]))
        #expect(!topology.isOnHiddenSpace([2]))
        #expect(!topology.isOnHiddenSpace([]))
        #expect(topology.isOnFullscreenSpace([3]))
        #expect(topology.steps(to: 1) == -1)
        #expect(topology.steps(to: 3) == 1)
        #expect(topology.steps(to: 2) == nil)
        #expect(SpaceTopology(managedDisplaySpaces: nil) == nil)
    }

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

    @Test func aSwitchPutsTheTargetFirstAndTheSourceSecond() {
        var history = UseHistory()
        history.recordFocus(window: 1, pid: 1)
        history.recordFocus(window: 2, pid: 2)
        history.recordFocus(window: 3, pid: 3)
        history.recordSwitch(to: Fixtures.window(1, pid: 1), from: Fixtures.window(3, pid: 3))
        #expect(history.windows == [1, 3, 2])
        history.recordSwitch(to: Fixtures.appEntry(9, "Finder"), from: Fixtures.window(1, pid: 1))
        #expect(history.windows.first == 1)
        #expect(history.apps.first == 9)
    }

    @Test func unusedWindowsFollowTheirAppsOrderThenScreenDepth() {
        var history = UseHistory()
        history.recordApp(2)
        history.recordApp(1)
        let entries = [Fixtures.window(10, pid: 2), Fixtures.window(11, pid: 1), Fixtures.window(12, pid: 1)]
        let ordered = history.ordered(entries, frontToBack: [12, 11, 10])
        #expect(ordered.map(\.windowID) == [12, 11, 10])
    }

    @Test func reconcilingDropsClosedWindowsAndAddsNewOnesAfterKnownOnes() {
        var history = UseHistory()
        history.recordFocus(window: 1, pid: 1)
        history.recordFocus(window: 2, pid: 1)
        history.reconcile(existingWindows: [1, 3], frontToBack: [3, 1], runningApps: [1])
        #expect(history.windows == [1, 3])
    }

    @Test func titlesFallBackToTheAppName() {
        let untitled = Fixtures.window(1, pid: 1, name: "Terminal", title: "  ")
        #expect(untitled.displayTitle == "Terminal")
        #expect(untitled.subtitle == nil)
        let named = Fixtures.window(2, pid: 1, name: "Terminal", title: "swift test")
        #expect(named.subtitle == "Terminal")
        #expect(Fixtures.window(3, pid: 1, name: "Notes", title: "notes").subtitle == nil)
    }

    @Test @MainActor func preferencesKeepValuesInRange() {
        #expect(SwitcherPreferences.clampedDelay(900) == 500)
        #expect(SwitcherPreferences.clampedDelay(-5) == 0)
        #expect(SwitcherPreferences.clampedColumns(1) == 2)
        #expect(SwitcherPreferences.clampedColumns(0) == 0)
        #expect(SwitcherPreferences.clampedColumns(40) == 10)
        let rules = SwitcherPreferences.rules([" com.a ": "never", "com.b": "bogus", "": "never"])
        #expect(rules == ["com.a": .never])
    }
}
