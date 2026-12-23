import ApplicationServices
import Testing
import os

@testable import SwitcherFeature

/// What decides whether the switcher can work.
struct ConditionsPollerTests {
    @Test func onlyWhatCoversADisplayFromAboveIsAGame() {
        func covering(_ frame: CGRect, level: Int, pid: pid_t = 1, opacity: Double = 1) -> Bool {
            let surface = Surface(id: 7, pid: pid, level: level, frame: frame, opacity: opacity, isOnScreen: true)
            let displays = [MadeUpDesktop.left, MadeUpDesktop.right]
            return !Conditions.covering([surface], front: 1, displays: displays).isEmpty
        }
        let whole = MadeUpDesktop.right
        #expect(covering(whole, level: 25) && covering(whole.insetBy(dx: -10, dy: -10), level: 1000))
        // An ordinary fullscreen app, something being dragged, a small overlay, an overlay one can
        // see through, and another app's.
        #expect(!covering(whole, level: 0) && !covering(whole, level: 500))
        #expect(!covering(CGRect(x: 1600, y: 0, width: 300, height: 100), level: 1000))
        #expect(!covering(whole, level: 25, opacity: 0.5) && !covering(whole, level: 25, pid: 2))
        #expect(Conditions(covering: [7]).reason { $0 == 7 } == nil)
        #expect(Conditions(covering: [7, 8]).reason { $0 == 7 } == .game)
    }

    /// Only reads, so it can use this Mac's real conditions.
    @Test func itTellsOfTheConditionsOnceAndGoesOnLooking() async {
        let (rounds, round) = AsyncStream.makeStream(of: Void.self)
        let changes = OSAllocatedUnfairLock(initialState: [Conditions]())
        let works = OSAllocatedUnfairLock(initialState: true)
        let poller = ConditionsPoller {
            round.yield()
            return works.withLock { $0 }
        } onChange: { conditions in
            changes.withLock { $0.append(conditions) }
        }
        poller.start(front: nil)
        var iterator = rounds.makeAsyncIterator()
        for _ in 0..<2 { await iterator.next() }
        poller.frontChanged(to: getpid())
        await iterator.next()
        // Keys that stay off are a change like any other, whatever the permission says.
        works.withLock { $0 = false }
        for _ in 0..<2 { await iterator.next() }
        poller.stop()
        let seen = changes.withLock { $0 }
        #expect(seen.first?.isTrusted == AXIsProcessTrusted())
        #expect(seen.first?.canWatchKeys == true && seen.last?.canWatchKeys == false)
        // Unless something really changed in that half second, once.
        #expect(!seen.isEmpty && zip(seen, seen.dropFirst()).allSatisfy { $0 != $1 })
    }
}
