import GaugeCore
import GaugeTestSupport
import SystemKit
import Testing

@testable import NetworkFeature

/// A scripted en0 snapshot with cumulative counters, `seconds` after the origin.
private func en0(in bytesIn: UInt32, out bytesOut: UInt32, at seconds: Int) -> Result<NetworkSnapshot, any Error> {
    .success(snapshot([record("en0", in: bytesIn, out: bytesOut)], at: seconds))
}

@Suite @MainActor struct NetworkModelTests {
    @Test func firstSampleIsBaselineSecondProducesRates() async {
        let model = NetworkModel(
            reader: FakeNetworkReader([en0(in: 0, out: 0, at: 0), en0(in: 2_000_000, out: 500_000, at: 2)]))
        await model.sample()
        #expect(model.usage == nil)
        #expect(model.downloadHistory.count == 0)
        #expect(model.latest != nil)
        #expect(model.status == .ok)

        await model.sample()
        #expect(model.usage?.download == 1_000_000)
        #expect(model.usage?.upload == 250_000)
        #expect(model.downloadHistory.count == 1)
        #expect(model.uploadHistory.last == 250_000)
    }

    @Test func readerFailureMarksStaleThenUnavailable() async {
        let model = NetworkModel(
            reader: FakeNetworkReader([
                en0(in: 0, out: 0, at: 0), en0(in: 2_000_000, out: 500_000, at: 2),
                .failure(ReadFailure()), .failure(ReadFailure()), .failure(ReadFailure()),
            ]))
        await model.sample()
        await model.sample()
        let good = model.usage

        await model.sample()
        #expect(model.status == .stale)
        #expect(model.displayedUsage == good)
        await model.sample()
        #expect(model.status == .stale)
        await model.sample()
        #expect(model.status == .unavailable)
        #expect(model.displayedUsage == nil)
    }

    @Test func failureBeforeAnySuccessIsUnavailable() async {
        let model = NetworkModel(reader: FakeNetworkReader([.failure(ReadFailure())]))
        await model.sample()
        #expect(model.status == .unavailable)
        #expect(model.usage == nil)
    }

    @Test func outOfOrderOrTooSoonSnapshotIsIgnored() async {
        let model = NetworkModel(
            reader: FakeNetworkReader([
                en0(in: 0, out: 0, at: 0), en0(in: 2_000_000, out: 500_000, at: 2),
                .success(snapshot([record("en0", in: 2_100_000, out: 500_000)], at: .milliseconds(2_100))),
                en0(in: 9_000_000, out: 9_000_000, at: 1),
            ]))
        for _ in 0..<4 { await model.sample() }
        #expect(model.usage?.download == 1_000_000)
        #expect(model.downloadHistory.count == 1)
        #expect(model.sessionReceived == 2_000_000)
    }

    @Test func tooSoonSnapshotStillRefreshesTheLatestState() async {
        let wifi = WiFiState(
            interfaceName: "en0", isPoweredOn: false, ssid: nil, rssi: nil, transmitRateMbps: nil, channel: nil,
            band: nil)
        let model = NetworkModel(
            reader: FakeNetworkReader([
                en0(in: 0, out: 0, at: 0), en0(in: 2_000_000, out: 0, at: 2),
                .success(
                    snapshot([record("en0", in: 2_100_000, out: 0)], wifi: wifi, at: .milliseconds(2_100))),
            ]))
        for _ in 0..<3 { await model.sample() }
        #expect(model.latest?.wifi == wifi)
        #expect(model.downloadHistory.count == 1)
    }

    @Test func historyIsBoundedByCapacity() async {
        let results = (0..<5).map { en0(in: UInt32($0) * 1_000, out: 0, at: $0) }
        let model = NetworkModel(reader: FakeNetworkReader(results), historyCapacity: 2)
        for _ in results { await model.sample() }
        #expect(model.downloadHistory.count == 2)
        #expect(model.uploadHistory.count == 2)
    }

    @Test func sessionTotalsAccumulateAndSurviveReset() async {
        let model = NetworkModel(
            reader: FakeNetworkReader([
                en0(in: 0, out: 0, at: 0), en0(in: 2_000_000, out: 500_000, at: 1),
                en0(in: 3_000_000, out: 500_000, at: 2),
            ]))
        for _ in 0..<3 { await model.sample() }
        #expect(model.sessionReceived == 3_000_000)
        #expect(model.sessionSent == 500_000)
        model.reset()
        #expect(model.sessionReceived == 3_000_000)
        #expect(model.sessionSent == 500_000)
    }

    @Test func includeWiFiReachesTheReader() async {
        let reader = FakeNetworkReader([en0(in: 0, out: 0, at: 0), en0(in: 0, out: 0, at: 1)])
        let model = NetworkModel(reader: reader)
        await model.sample()
        model.includeWiFi = true
        await model.sample()
        #expect(reader.includeWiFiRequests == [false, true])
    }

    /// As in every module. The pause only takes away what the next reading is compared with.
    @Test func afterAPauseTheLastRatesStayForTwoFailedReads() async {
        let model = NetworkModel(reader: FakeNetworkReader([en0(in: 0, out: 0, at: 0), en0(in: 2_000, out: 0, at: 1)]))
        for _ in 0..<2 { await model.sample() }
        model.reset()
        // The reader has nothing more: every read fails.
        for _ in 0..<2 {
            await model.sample()
            #expect(model.status == .stale && model.displayedUsage?.download == 2_000)
        }
        await model.sample()
        #expect(model.status == .unavailable && model.displayedUsage == nil)
    }

    /// The first good read after a pause is only a baseline. Nothing from before the failure may show then.
    @Test func noOldValueComesBackAfterADash() async {
        let model = NetworkModel(
            reader: FakeNetworkReader(
                [en0(in: 0, out: 0, at: 0), en0(in: 2_000, out: 0, at: 1)]
                    + Array(repeating: .failure(ReadFailure()), count: 3) + [en0(in: 9_000, out: 0, at: 20)]))
        for _ in 0..<5 { await model.sample() }
        #expect(model.status == .unavailable)
        model.reset()
        await model.sample()
        #expect(model.status == .ok && model.displayedUsage == nil)
    }
}
