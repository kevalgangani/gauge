import CoreGraphics
import Foundation
import Testing

@testable import SwitcherFeature

/// The order of the list and what is marked at first.
struct ListOrderTests {
    /// Three apps, each with two windows, front to back 1, 3, 5, 2, 4, 6.
    private func desktop() -> MadeUpDesktop {
        var desktop = MadeUpDesktop()
        for (name, pid) in [("One", 100), ("Two", 200), ("Three", 300)] { desktop.app(name, pid_t(pid)) }
        for (window, pid) in [(1, 100), (3, 200), (5, 300), (2, 100), (4, 200), (6, 300)] {
            desktop.window(CGWindowID(window), of: pid_t(pid))
        }
        return desktop
    }

    private func mark(_ list: SwitcherList, front: pid_t?, backwards: Bool = false) -> Int? {
        let mark = list.firstMark(isBackwards: backwards, frontApp: front)
        return list.entries.first { $0.id == mark }?.number
    }

    @Test func windowsAreOrderedByUseNotApps() {
        let list = desktop().builder(front: 100, focused: 1, used: [1, 4, 2, 6]).list(for: .apps)
        #expect(list.numbers == [1, 4, 2, 6, 3, 5])
        #expect(mark(list, front: 100) == 4)
        #expect(mark(list, front: 100, backwards: true) == 5)
    }

    @Test func thoseNotUsedComeInViewFrontToBackThenByTheirApp() {
        var desktop = desktop()
        desktop.window(7, of: 100, space: 2)
        desktop.window(8, of: 200, space: 2)
        desktop.window(9, of: 300, kind: .dialog) { $0.isMinimized = true }
        let list = desktop.builder(front: 100, focused: 1, used: [1], usedApps: [100, 300, 200]).list(for: .apps)
        #expect(list.numbers == [1, 3, 5, 2, 4, 6, 7, 9, 8])
    }

    @Test func theFrontWindowIsFirstWhateverWasUsedLast() {
        let list = desktop().builder(front: 200, focused: 4, used: [1, 4, 3]).list(for: .apps)
        #expect(list.numbers.prefix(3) == [4, 1, 3])
        #expect(mark(list, front: 200) == 1)
    }

    @Test func whenTheFocusedWindowIsNotKnownAVisibleOneOfTheFrontAppIsFirst() {
        for focused in [nil, 99] as [CGWindowID?] {
            let list = desktop().builder(front: 300, focused: focused, used: [1, 2]).list(for: .apps)
            #expect(list.numbers.prefix(3) == [5, 1, 2])
        }
    }

    @Test func theFrontAppsOwnEntryIsFirstWhenItHasNoWindow() {
        var desktop = desktop()
        desktop.app("Finder", 5, bundleID: RunningApp.finderID)
        let list = desktop.builder(front: 5, used: [4, 1]).list(for: .apps)
        #expect(list.numbers.prefix(3) == [-5, 4, 1])
        #expect(mark(list, front: 5) == 4)
    }

    @Test func whenNothingOfTheFrontAppIsListedTheFirstEntryIsMarked() {
        let list = desktop().builder(front: 999, used: [4, 1]).list(for: .apps)
        #expect(list.numbers.prefix(2) == [4, 1])
        #expect(mark(list, front: 999) == 4)
        #expect(mark(list, front: nil) == 4)
    }

    @Test func afterMinimizingTheOnlyWindowTheNextOneIsMarked() {
        var desktop = MadeUpDesktop()
        desktop.app("One", 100)
        desktop.app("Two", 200)
        desktop.window(1, of: 100, kind: .dialog) { $0.isMinimized = true }
        desktop.window(2, of: 200)
        let list = desktop.builder(front: 100, used: [1, 2]).list(for: .apps)
        #expect(list.numbers == [1, 2] && mark(list, front: 100) == 2)
        #expect(mark(desktop.builder(front: 100, used: [1]).list(for: .windows), front: 100) == 1)
    }

    /// Chosen a moment ago, it is still coming out of the Dock when the switcher opens again.
    @Test func aWindowOnItsWayCountsAsTheFrontOne() {
        var desktop = MadeUpDesktop()
        desktop.app("One", 100)
        desktop.window(1, of: 100)
        desktop.window(2, of: 100) { $0.isMinimized = true }
        var builder = desktop.builder(front: 100, focused: 2, used: [2, 1])
        #expect(mark(builder.list(for: .windows), front: 100) == 2)
        builder.isFocusExpected = true
        let list = builder.list(for: .windows)
        #expect(list.numbers == [2, 1] && mark(list, front: 100) == 1)
    }

    @Test func aSingleEntryIsMarked() {
        var desktop = MadeUpDesktop()
        desktop.app("One", 100)
        desktop.window(1, of: 100)
        let list = desktop.builder(front: 100, focused: 1).list(for: .windows)
        #expect(mark(list, front: 100) == 1 && mark(list, front: 100, backwards: true) == 1)
        #expect(SwitcherList(entries: [], startsWithFront: false).firstMark(isBackwards: false, frontApp: 1) == nil)
    }

    @Test func thePreviousWindowStaysWithinTheLimit() {
        var desktop = MadeUpDesktop()
        desktop.app("One", 100)
        for id in 1...CGWindowID(ListBuilder.limit + 5) {
            desktop.window(id, of: 100, kind: .dialog) { $0.isMinimized = true }
        }
        desktop.app("Two", 200)
        desktop.window(900, of: 200)
        desktop.window(901, of: 200)
        let used = Array(1...CGWindowID(ListBuilder.limit + 5)) + [900, 901]
        let list = desktop.builder(front: 100, used: used).list(for: .apps)
        #expect(mark(list, front: 100) == 900 && list.numbers.count == ListBuilder.limit)
    }

    @Test func groupsAreInTheOrderOfTheirFirstEntryWithWindowlessAppsApart() {
        var desktop = desktop()
        desktop.app("Finder", 5, bundleID: RunningApp.finderID)
        let list = desktop.builder(front: 5, used: [4, 1, 3]).list(for: .apps)
        let groups = AppGroup.groups(of: list.entries)
        #expect(groups.map(\.id) == [200, 100, 300, 5])
        #expect(groups.first?.entries.map(\.number) == [4, 3])
        #expect(groups.map(\.hasWindow) == [true, true, true, false])
    }
}

/// Which focus changes count as use.
@MainActor
struct FocusHistoryTests {
    /// Pauses that end only when the test says so.
    @MainActor
    private final class Clock {
        private var waiting: [(duration: Duration, end: CheckedContinuation<Void, any Error>)] = []

        func pause(_ duration: Duration) async throws {
            try Task.checkCancellation()
            try await withCheckedThrowingContinuation { waiting.append((duration, $0)) }
        }

        /// Ends every pause of `duration`, once there is one.
        func pass(_ duration: Duration) async {
            while !waiting.contains(where: { $0.duration == duration }) { await Task.yield() }
            let done = waiting.filter { $0.duration == duration }
            waiting.removeAll { $0.duration == duration }
            for pause in done { pause.end.resume() }
            for _ in 0..<10 { await Task.yield() }
        }
    }

    private let clock = Clock()
    private let history: FocusHistory

    init() {
        history = FocusHistory { [clock] in try await clock.pause($0) }
    }

    private func use(_ window: CGWindowID) async {
        history.focusMoved(to: window)
        await clock.pass(FocusHistory.settling)
    }

    @Test func aWindowThatKeepsFocusWasUsed() async {
        await use(1)
        await use(2)
        #expect(history.order.windows == [2, 1])
        await use(1)
        #expect(history.order.windows == [1, 2])
    }

    @Test func aClickInTheDockUsesOnlyTheWindowLeftInFront() async {
        await use(9)
        for window in [1, 2, 3] as [CGWindowID] { history.focusMoved(to: window) }
        #expect(history.order.windows == [9])
        await clock.pass(FocusHistory.settling)
        #expect(history.order.windows == [3, 9])
    }

    @Test func openingTheSwitcherDoesNotWait() async {
        await use(1)
        history.focusMoved(to: 2)
        history.settleNow()
        #expect(history.order.windows == [2, 1])
    }

    @Test func anAppWithNoWindowDoesNotReorderTheWindows() async {
        await use(1)
        await use(2)
        history.appCameForward(77)
        history.focusMoved(to: nil)
        #expect(history.order.windows == [2, 1])
        #expect(history.order.apps == [77])
    }

    @Test func aChosenWindowCountsAtOnceAndItsAppsOthersDoNotWhileItArrives() async {
        await use(1)
        history.chose(2)
        #expect(history.order.windows == [2, 1])
        history.focusMoved(to: 3)
        history.settleNow()
        #expect(history.order.windows == [2, 1])
        history.focusMoved(to: 2)
        await clock.pass(FocusHistory.settling)
        history.focusMoved(to: 3)
        await clock.pass(FocusHistory.settling)
        #expect(history.order.windows == [3, 2, 1])
    }

    @Test func aChosenWindowThatNeverArrivesGivesWayToWhatHasFocus() async {
        await use(1)
        history.chose(2)
        history.focusMoved(to: 3)
        await clock.pass(FocusHistory.arrival)
        await clock.pass(FocusHistory.settling)
        #expect(history.order.windows == [3, 2, 1])
    }

    @Test func closedWindowsAndEndedAppsAreForgotten() async {
        await use(1)
        await use(2)
        history.start(with: [7, 8])
        history.focusMoved(to: 3)
        history.forget(window: 3)
        history.settleNow()
        history.forget(window: 1)
        history.forget(app: 7)
        #expect(history.order.windows == [2] && history.order.apps == [8])
    }

    @Test func theOrderDoesNotGrowForever() {
        var order = UseOrder()
        for id in 1...CGWindowID(UseOrder.limit + 50) { order.use(window: id) }
        #expect(order.windows.count == UseOrder.limit)
        #expect(order.windows.first == CGWindowID(UseOrder.limit + 50))
    }
}
