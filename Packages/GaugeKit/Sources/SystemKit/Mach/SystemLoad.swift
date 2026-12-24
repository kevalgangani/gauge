// Hand-written over libc and sysctl calls: no maintained Swift library wraps them.
import Darwin
import Foundation

/// The run-queue load averages over the last 1, 5 and 15 minutes (`getloadavg`).
///
/// A load of 1 means one core's worth of runnable threads on average; on an n-core Mac
/// the machine is fully busy at n.
public struct LoadAverage: Sendable, Equatable {
    /// Average over the last minute.
    public let oneMinute: Double
    /// Average over the last 5 minutes.
    public let fiveMinutes: Double
    /// Average over the last 15 minutes.
    public let fifteenMinutes: Double

    /// Creates a load average record.
    public init(oneMinute: Double, fiveMinutes: Double, fifteenMinutes: Double) {
        self.oneMinute = oneMinute
        self.fiveMinutes = fiveMinutes
        self.fifteenMinutes = fifteenMinutes
    }
}

/// System-wide load and boot time.
public enum SystemLoad {
    /// Returns the 1, 5 and 15 minute load averages via `getloadavg`.
    public static func loadAverage() throws -> LoadAverage {
        var samples = [Double](repeating: 0, count: 3)
        let count = getloadavg(&samples, 3)
        guard count == 3 else {
            throw SystemKitError.kernel(operation: "getloadavg", code: count < 0 ? errno : count)
        }
        return LoadAverage(oneMinute: samples[0], fiveMinutes: samples[1], fifteenMinutes: samples[2])
    }

    /// Returns when the Mac last started, via `sysctl kern.boottime`.
    public static func bootTime() throws -> Date {
        let time = try Sysctl.value("kern.boottime", initial: timeval())
        let seconds = Double(time.tv_sec) + Double(time.tv_usec) / 1_000_000
        return Date(timeIntervalSince1970: seconds)
    }
}
