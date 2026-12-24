import GaugeCore
import GaugeTestSupport
import Testing

@testable import DiskFeature

private let idle = [drive(1, read: 0, written: 0)]
private let busy = [drive(1, read: 6_000_000, written: 1_000_000)]

/// Pins what Disk's activity shows around a pause and failed reads.
@Suite @MainActor struct DiskModelPauseTests {
    private func model(_ reader: FakeDiskReader) -> DiskModel { DiskModel(reader: reader) }

    /// As in every module. The pause only takes away what the next reading is compared with.
    @Test func afterAPauseTheLastRatesStayForTwoFailedReads() async {
        let model = model(
            FakeDiskReader(activity: [.success(activity(idle, at: 0)), .success(activity(busy, at: 2))]))
        for _ in 0..<2 { await model.sample() }
        model.resetBaseline()
        // The reader has nothing more: every read fails.
        for _ in 0..<2 {
            await model.sample()
            #expect(model.activityStatus == .stale && model.displayedRates != nil)
        }
        await model.sample()
        #expect(model.activityStatus == .unavailable && model.displayedRates == nil)
    }

    /// As in every module: two failed reads before a pause and two after it aren't four in a row.
    @Test func aPauseStartsTheCountOfFailedReadsAgain() async {
        let model = model(
            FakeDiskReader(activity: [.success(activity(idle, at: 0)), .success(activity(busy, at: 2))]))
        for _ in 0..<2 { await model.sample() }
        for _ in 0..<2 {
            for _ in 0..<2 {
                await model.sample()
                #expect(model.activityStatus == .stale)
            }
            model.resetBaseline()
        }
        for _ in 0..<3 { await model.sample() }
        #expect(model.activityStatus == .unavailable)
    }

    /// The first good read after a pause is only a baseline. Nothing from before the failure may show then.
    @Test func noOldValueComesBackAfterADash() async {
        let model = model(
            FakeDiskReader(
                activity: [.success(activity(idle, at: 0)), .success(activity(busy, at: 2))]
                    + Array(repeating: .failure(ReadFailure()), count: 3) + [.success(activity(idle, at: 20))]))
        for _ in 0..<5 { await model.sample() }
        #expect(model.activityStatus == .unavailable)
        model.resetBaseline()
        await model.sample()
        #expect(model.activityStatus == .ok && model.displayedRates == nil && model.driveRates.isEmpty)
        #expect(model.activityLoadState == .loading)
    }
}
