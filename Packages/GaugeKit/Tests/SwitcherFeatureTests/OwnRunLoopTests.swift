import Foundation
import Testing

@testable import GaugeTestSupport

/// Pressing AppKit's controls stops the main run loop, at once or whenever AppKit gets round to it.
@Suite(.survivesRunLoopStops)
@MainActor
struct OwnRunLoopTests {
    @Test func aStopAtAnyTimeDoesNotEndTheTestRun() async throws {
        for _ in 0..<3 {
            CFRunLoopStop(CFRunLoopGetMain())
            // As AppKit does: from a block that runs after whoever queued it has gone on.
            RunLoop.main.perform { CFRunLoopStop(CFRunLoopGetCurrent()) }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    /// The loop that keeps the run going is never left, so it must know when it would be inside one
    /// that a test wants to leave.
    @Test func aLoopThatATestRunsIsCounted() {
        let outside = MainLoopKeeper.innerLoops
        var inside = 0
        inOwnRunLoop { inside = MainLoopKeeper.innerLoops }
        #expect(inside == outside + 1)
        #expect(MainLoopKeeper.innerLoops == outside)
    }
}
