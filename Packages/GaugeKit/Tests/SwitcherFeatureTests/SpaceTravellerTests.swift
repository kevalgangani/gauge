import AppKit
import Testing

@testable import SwitcherFeature

/// A row of Spaces on one display, with a clock of its own: waiting jumps to the next change or
/// to the deadline.
@MainActor
private final class FakeDesk: SpaceDesk {
    private(set) var now = ContinuousClock.now
    /// The Space showing, and the one the window is on; nil once the window has gone.
    var current: Int
    var windowSpace: Int?
    /// What a press does to the Space showing.
    var move: (Int) -> Int? = { $0 }
    var shortcutsWork = true
    /// Whether macOS announces the changes that presses make.
    var announces = true
    private(set) var presses: [SpaceDirection] = []
    private(set) var waits = 0
    /// Runs as a wait begins, given how many came before it.
    var onWait: (Int) -> Void = { _ in }
    private struct Change {
        let at: ContinuousClock.Instant
        let isAnnounced: Bool
        let happen: () -> Void
    }
    private var changes: [Change] = []
    private let started: ContinuousClock.Instant

    init(current: Int, windowSpace: Int?) {
        self.current = current
        self.windowSpace = windowSpace
        started = now
    }

    var elapsed: Duration { started.duration(to: now) }

    func after(_ delay: Duration, announced: Bool = true, _ change: @escaping () -> Void) {
        changes.append(Change(at: now + delay, isAnnounced: announced, happen: change))
        changes.sort { $0.at < $1.at }
    }

    func place(of window: CGWindowID) -> SpacePlace {
        guard let windowSpace else { return .unknown }
        return windowSpace == current ? .showing : .away(windowSpace - current)
    }

    func pressShortcut(_ direction: SpaceDirection, toReach window: CGWindowID) -> Bool {
        guard shortcutsWork else { return false }
        presses.append(direction)
        if let step = move(direction == .left ? -1 : 1) {
            after(.milliseconds(600), announced: announces) { self.current += step }
        }
        return true
    }

    func waitForSpaceChange(until deadline: ContinuousClock.Instant) async -> Bool {
        onWait(waits)
        waits += 1
        await Task.yield()
        while !Task.isCancelled, let next = changes.first, next.at <= deadline {
            changes.removeFirst()
            now = next.at
            next.happen()
            if next.isAnnounced { return true }
        }
        if !Task.isCancelled { now = deadline }
        return false
    }
}

@MainActor
struct SpaceTravellerTests {
    /// Sends a traveller to window 1 and waits for the trip to end; returns how often the window
    /// was brought forward. `macOSGoes` is what bringing it forward does the first time.
    private func travel(_ desk: FakeDesk, macOSGoes: (() -> Void)? = nil) async -> Int {
        let traveller = SpaceTraveller(desk: desk)
        var count = 0
        traveller.go(to: 1) {
            count += 1
            if count == 1 { macOSGoes?() }
        }
        await traveller.trip?.value
        return count
    }

    @Test func whenMacOSGoesThereByItselfNothingIsPressed() async {
        let desk = FakeDesk(current: 0, windowSpace: 4)
        let count = await travel(desk) { desk.after(.milliseconds(700)) { desk.current = 4 } }
        #expect(desk.presses.isEmpty)
        #expect(count == 2)
        #expect(desk.elapsed == .milliseconds(700))
    }

    @Test func aWindowInSightIsJustBroughtForward() async {
        let desk = FakeDesk(current: 2, windowSpace: 2)
        #expect(await travel(desk) == 1)
        #expect(desk.waits == 0)
    }

    @Test func itPressesOnceForEachSpaceInTheRightDirection() async {
        let right = FakeDesk(current: 1, windowSpace: 4)
        #expect(await travel(right) == 2)
        #expect(right.presses == [.right, .right, .right])
        // Each press follows the change before it: no waiting for time to run out in between.
        #expect(right.elapsed == SpaceTraveller.patience + .milliseconds(1800))
        let left = FakeDesk(current: 2, windowSpace: 0)
        #expect(await travel(left) == 2)
        #expect(left.presses == [.left, .left])
    }

    @Test func whenMacOSStopsShortItGoesTheRestOfTheWay() async {
        let desk = FakeDesk(current: 0, windowSpace: 3)
        let count = await travel(desk) { desk.after(.milliseconds(500)) { desk.current = 4 } }
        #expect(desk.presses == [.left])
        #expect(count == 2)
    }

    @Test func aChangeThatIsNotAnnouncedIsFoundWhenTimeRunsOut() async {
        let desk = FakeDesk(current: 0, windowSpace: 2)
        desk.announces = false
        #expect(await travel(desk) == 2)
        #expect(desk.presses == [.right, .right])
        #expect(desk.elapsed == SpaceTraveller.patience * 3)
    }

    @Test func aShortcutThatIsOffIsNotPressed() async {
        let desk = FakeDesk(current: 0, windowSpace: 2)
        desk.shortcutsWork = false
        #expect(await travel(desk) == 1)
        #expect(desk.presses.isEmpty)
        #expect(desk.elapsed == SpaceTraveller.patience)
    }

    @Test func aPressWithoutProgressIsTheLast() async {
        let stuck = FakeDesk(current: 0, windowSpace: 2)
        stuck.move = { _ in nil }
        #expect(await travel(stuck) == 1)
        #expect(stuck.presses == [.right])
        let backwards = FakeDesk(current: 5, windowSpace: 7)
        backwards.move = { -$0 }
        #expect(await travel(backwards) == 1)
        #expect(backwards.presses == [.right])
    }

    @Test func aChangeOnAnotherDisplayIsWaitedThrough() async {
        let desk = FakeDesk(current: 0, windowSpace: 1)
        let count = await travel(desk) {
            desk.after(.milliseconds(100)) {}
            desk.after(.milliseconds(200)) {}
        }
        #expect(desk.presses == [.right])
        #expect(count == 2)
        #expect(desk.elapsed == SpaceTraveller.patience + .milliseconds(600))
    }

    @Test func aWindowThatClosesEndsTheTrip() async {
        let desk = FakeDesk(current: 0, windowSpace: 3)
        desk.move = { step in
            desk.windowSpace = nil
            return step
        }
        #expect(await travel(desk) == 1)
        #expect(desk.presses == [.right])
    }

    @Test func aSpaceTooFarAwayIsNotPressedFor() async {
        let edge = FakeDesk(current: 0, windowSpace: SpaceTraveller.farthest)
        #expect(await travel(edge) == 2)
        #expect(edge.presses.count == SpaceTraveller.farthest)
        let beyond = FakeDesk(current: 0, windowSpace: SpaceTraveller.farthest + 1)
        #expect(await travel(beyond) == 1)
        #expect(beyond.presses.isEmpty)
    }

    @Test func aNewTripCancelsTheOneUnderWay() async {
        let desk = FakeDesk(current: 0, windowSpace: 5)
        let traveller = SpaceTraveller(desk: desk)
        var brought: [String] = []
        // The first wait is for macOS, the next ones each follow a press.
        desk.onWait = { wait in
            guard wait == 2 else { return }
            desk.windowSpace = desk.current - 1
            traveller.go(to: 2) { brought.append("second") }
        }
        traveller.go(to: 1) { brought.append("first") }
        let first = traveller.trip
        await first?.value
        await traveller.trip?.value
        #expect(brought == ["first", "second", "second"])
        #expect(desk.presses.prefix(2) == [.right, .right])
        #expect(!desk.presses.dropFirst(2).contains(.right))
    }

    @Test func cancellingStopsAtOnce() async {
        let desk = FakeDesk(current: 0, windowSpace: 5)
        let traveller = SpaceTraveller(desk: desk)
        var count = 0
        desk.onWait = { wait in if wait == 1 { traveller.cancel() } }
        traveller.go(to: 1) { count += 1 }
        let trip = traveller.trip
        await trip?.value
        #expect(desk.presses == [.right])
        #expect(count == 1)
        #expect(traveller.trip == nil)
    }
}

/// Pins waiting for macOS's own notification.
@MainActor
struct DesktopSpacesTests {
    @Test func theWaitEndsWithTheNotificationTheDeadlineOrCancelling() async {
        let desk = DesktopSpaces()
        #expect(await desk.waitForSpaceChange(until: .now + .milliseconds(20)) == false)

        // Posted until it is heard, since the wait may begin after the first.
        let posts = Task {
            while !Task.isCancelled {
                let center = NSWorkspace.shared.notificationCenter
                center.post(name: NSWorkspace.activeSpaceDidChangeNotification, object: nil)
                try? await Task.sleep(for: .milliseconds(5))
            }
        }
        #expect(await desk.waitForSpaceChange(until: .now + .seconds(60)))
        posts.cancel()

        let cancelled = Task { await desk.waitForSpaceChange(until: .now + .seconds(60)) }
        await Task.yield()
        cancelled.cancel()
        #expect(await cancelled.value == false)
    }

    @Test func aWindowThatDoesNotExistIsNowhere() {
        #expect(DesktopSpaces().place(of: .max) == .unknown)
    }
}
