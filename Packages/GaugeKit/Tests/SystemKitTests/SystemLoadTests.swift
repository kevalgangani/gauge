import Foundation
import Testing

@testable import SystemKit

/// `getloadavg` and `kern.boottime` work on CI virtual machines, so these are not tagged `.hardware`.
@Suite struct SystemLoadTests {
    @Test func loadAveragesAreFiniteAndNonNegative() throws {
        let load = try SystemLoad.loadAverage()
        for value in [load.oneMinute, load.fiveMinutes, load.fifteenMinutes] {
            #expect(value.isFinite)
            #expect(value >= 0)
        }
    }

    @Test func bootTimeIsInThePastAndAgreesWithUptime() throws {
        let boot = try SystemLoad.bootTime()
        let uptime = ProcessInfo.processInfo.systemUptime
        #expect(boot < .now)
        // systemUptime excludes sleep, so the boot time is at least that long ago, but for what macOS has
        // corrected its clock by since then: seconds, on a Mac that is up for days.
        #expect(Date.now.timeIntervalSince(boot) >= uptime - 60)
    }
}
