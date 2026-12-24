import GaugeTestSupport
import NetworkFeature
import os

/// A reader that returns scripted results in order, then fails.
final class FakeNetworkReader: NetworkReading {
    private let script: ReadScript<NetworkSnapshot>
    private let includeWiFiLog = OSAllocatedUnfairLock<[Bool]>(initialState: [])

    init(_ results: [Result<NetworkSnapshot, any Error>]) {
        script = ReadScript(results)
    }

    /// The `includeWiFi` argument of every read so far.
    var includeWiFiRequests: [Bool] { includeWiFiLog.withLock { $0 } }

    /// How many reads have been attempted.
    var readCount: Int { includeWiFiRequests.count }

    func read(includeWiFi: Bool) throws -> NetworkSnapshot {
        includeWiFiLog.withLock { $0.append(includeWiFi) }
        return try script.next()
    }
}
