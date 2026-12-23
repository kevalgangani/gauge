import Foundation
import GaugeTestSupport
import Testing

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
}
