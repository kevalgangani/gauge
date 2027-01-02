import Foundation
import GaugeTestSupport
import Testing
import os

@testable import SystemKit

/// Pins what ends a helper process: too much memory, and the end of the one that started it.
@Suite struct HelperLifeTests {
    /// Touched, so it counts.
    private func allocate(_ bytes: Int) -> UnsafeMutableRawPointer {
        let memory = UnsafeMutableRawPointer.allocate(byteCount: bytes, alignment: 16_384)
        memset(memory, 1, bytes)
        return memory
    }

    /// With the memory of this process, in which other tests run.
    @Test func memoryIsWatchedWhileItIsTaken() async throws {
        let now = try #require(Processes.memoryFootprint(of: getpid()))
        let calls = OSAllocatedUnfairLock(initialState: 0)
        let watch = MemoryWatch(limit: now + 600_000_000) { calls.withLock { $0 += 1 } }
        try await Task.sleep(for: .milliseconds(50))
        #expect(calls.withLock { $0 } == 0)
        let memory = allocate(900_000_000)
        #expect(await waitUntil { calls.withLock { $0 } > 0 })
        memory.deallocate()
        try await Task.sleep(for: .milliseconds(50))
        // Once is enough.
        #expect(calls.withLock { $0 } == 1)
        watch.stop()
    }

    @Test func aWatchThatWasStoppedSaysNothing() async throws {
        let (bytes, calls) = (OSAllocatedUnfairLock<UInt64>(initialState: 0), OSAllocatedUnfairLock(initialState: 0))
        let watch = MemoryWatch(limit: 10, read: { bytes.withLock { $0 } }, onExcess: { calls.withLock { $0 += 1 } })
        watch.stop()
        bytes.withLock { $0 = 11 }
        try await Task.sleep(for: .milliseconds(50))
        #expect(calls.withLock { $0 } == 0)
    }

    /// After a crash of Gauge nobody else ends the process.
    @Test func itNoticesThatItsParentIsGone() async throws {
        let parent = Process()
        parent.executableURL = URL(filePath: "/bin/sleep")
        parent.arguments = ["60"]
        try parent.run()
        let ends = OSAllocatedUnfairLock(initialState: 0)
        HelperLife.whenGone(parent.processIdentifier) { ends.withLock { $0 += 1 } }
        try await Task.sleep(for: .milliseconds(50))
        #expect(ends.withLock { $0 } == 0)
        parent.terminate()
        #expect(await waitUntil { ends.withLock { $0 } > 0 })
        // It was gone before anybody looked.
        // `waitUntilExit()` hears of the end only on the thread that started it, which the test may have left.
        #expect(await waitUntil { !parent.isRunning })
        let late = OSAllocatedUnfairLock(initialState: 0)
        HelperLife.whenGone(parent.processIdentifier) { late.withLock { $0 += 1 } }
        #expect(await waitUntil { late.withLock { $0 } > 0 })
    }
}
