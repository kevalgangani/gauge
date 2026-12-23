import Foundation
import Testing

@testable import SystemKit

/// Reads the real energy counters; the process followed is the test's own.
struct ProcessEnergyTests {
    @Test func listsThisProcessAsOneRun() throws {
        let first = try #require(Processes.energy().first { $0.pid == getpid() })
        let second = try #require(Processes.energy().first { $0.pid == getpid() })
        #expect(!first.name.isEmpty)
        #expect(first.startedAt > 0)
        #expect(second.startedAt == first.startedAt)
        #expect(second.nanojoules >= first.nanojoules)
    }

    @Test func startsTellRunsOfAProcessApart() throws {
        let sleep = Process()
        sleep.executableURL = URL(filePath: "/bin/sleep")
        sleep.arguments = ["30"]
        try sleep.run()
        let energy = Processes.energy()
        let pid = sleep.processIdentifier
        sleep.terminate()
        sleep.waitUntilExit()
        let own = try #require(energy.first { $0.pid == getpid() })
        let other = try #require(energy.first { $0.pid == pid })
        #expect(other.startedAt > own.startedAt)
        #expect(!Processes.energy().contains { $0.pid == pid && $0.startedAt == other.startedAt })
    }

    /// A core kept busy draws some watts: neither microwatts nor kilowatts, which another unit
    /// would give. Virtual machines don't count energy.
    @Test(.tags(.hardware), .enabled(if: !skipHardware)) func aBusyCoreReadsInWatts() throws {
        let clock = ContinuousClock()
        let before = try #require(Processes.energy().first { $0.pid == getpid() })
        let start = clock.now
        var value = 1.0
        while clock.now - start < .milliseconds(300) {
            value = (value * 1.000_1 + 0.5).truncatingRemainder(dividingBy: 7)
        }
        let elapsed = clock.now - start
        let after = try #require(Processes.energy().first { $0.pid == getpid() })
        let watts = Double(after.nanojoules - before.nanojoules) / (elapsed / .nanoseconds(1))
        #expect(value.isFinite)
        #expect(watts > 0.01 && watts < 300)
    }
}
