import Foundation
import GaugeCore
import Testing

@testable import HistoryKit

@MainActor
@Suite struct HistoryRecorderTests {
    private func makeRecorder(
        _ directory: URL, clock: ManualClock, source: FakeSource, isEnabled: Bool = true
    ) throws -> (HistoryRecorder, HistoryStore) {
        let store = try HistoryStore(directory: directory)
        let recorder = HistoryRecorder(
            sources: [source], store: store, clock: clock.historyClock, isEnabled: isEnabled)
        return (recorder, store)
    }

    @Test func flushesEveryFifteenTicks() async throws {
        try await withTemporaryDirectory { directory in
            let clock = ManualClock(now: recorderTestStart)
            let source = FakeSource()
            let (recorder, store) = try makeRecorder(directory, clock: clock, source: source)
            await recorder.record(14, source: source, clock: clock)
            await recorder.waitForQueuedWork()
            #expect(try await storedPoints(store).isEmpty)
            clock.advance(by: 2)
            source.enqueue(upload(1))
            await recorder.tick()
            await recorder.waitForQueuedWork()
            #expect(try await storedPoints(store).count == 15)
        }
    }

    @Test func staleSourcesRecordNothing() async throws {
        try await withTemporaryDirectory { directory in
            let clock = ManualClock(now: recorderTestStart)
            let source = FakeSource()
            let (recorder, store) = try makeRecorder(directory, clock: clock, source: source)
            for _ in 0..<5 {
                await recorder.tick()
                clock.advance(by: 2)
            }
            await recorder.flush()
            #expect(try await storedPoints(store).isEmpty)
        }
    }

    @Test func skipsFirstTickAfterWake() async throws {
        try await withTemporaryDirectory { directory in
            let clock = ManualClock(now: recorderTestStart)
            let source = FakeSource(values: [upload(1), upload(99), upload(5)])
            let (recorder, store) = try makeRecorder(directory, clock: clock, source: source)
            await recorder.tick()
            recorder.systemDidWake()
            clock.advance(by: 2)
            await recorder.tick()
            clock.advance(by: 2)
            await recorder.tick()
            await recorder.flush()
            let points = try await storedPoints(store)
            #expect(points.map(\.max) == [1, 5])
        }
    }

    /// A module that samples only for an alert isn't recorded, and what it read meanwhile isn't
    /// written once it is.
    @Test func leavesOutSourcesTheAppDoesNotRecord() async throws {
        try await withTemporaryDirectory { directory in
            let clock = ManualClock(now: recorderTestStart)
            let source = FakeSource(values: [upload(1), upload(2)])
            let (recorder, store) = try makeRecorder(directory, clock: clock, source: source)
            var asked: [FeatureID] = []
            recorder.isRecorded = { source in
                asked.append(source.historySourceID)
                return false
            }
            await recorder.tick()
            #expect(asked == ["network"])
            recorder.isRecorded = { _ in true }
            clock.advance(by: 2)
            await recorder.tick()
            await recorder.flush()
            #expect(try await storedPoints(store).map(\.average) == [2])
        }
    }

    @Test func flushesOnSleep() async throws {
        try await withTemporaryDirectory { directory in
            let clock = ManualClock(now: recorderTestStart)
            let source = FakeSource()
            let (recorder, store) = try makeRecorder(directory, clock: clock, source: source)
            await recorder.record(3, source: source, clock: clock)
            await recorder.systemWillSleep()
            #expect(try await storedPoints(store).count == 3)
        }
    }

    @Test func valueAddedToAFlushedBucketReachesTheDayTier() async throws {
        try await withTemporaryDirectory { directory in
            let minute = recorderTestStart
            let clock = ManualClock(now: minute + 59)
            let source = FakeSource()
            let (recorder, store) = try makeRecorder(directory, clock: clock, source: source)
            // The open bucket [58, 60) holds 1 when a flush runs just after the minute ends.
            source.enqueue(upload(1))
            await recorder.tick()
            clock.advance(by: 1)
            await recorder.flush()
            // A small NTP slew puts the next reading back in that bucket; the next flush writes it.
            clock.advance(by: 1, wall: minute + 59)
            source.enqueue(upload(3))
            await recorder.tick()
            await recorder.flush()
            // Later readings move the flushed-through time past the minute so it rolls up.
            clock.advance(by: 3)
            await recorder.record(3, source: source, clock: clock)
            await recorder.flush()
            let day = try await storedPoints(store, .day)
            #expect(day.first == HistoryPoint(time: minute, min: 1, average: 2, max: 3, count: 2))
        }
    }

    @Test func bufferIsCappedWhileWritesFail() async throws {
        let clock = ManualClock(now: recorderTestStart)
        let source = FakeSource()
        let store = FailingStore()
        let recorder = HistoryRecorder(sources: [source], store: store, clock: clock.historyClock, isEnabled: true)
        // Let each queued flush fail before ticking on, so later ticks run while writes are failing
        // and the per-tick cap has to hold the buffer (400 isn't a multiple of 15).
        for index in 0..<400 {
            if index > 0 { clock.advance(by: 2) }
            source.enqueue(upload(1))
            await recorder.tick()
            if (index + 1).isMultiple(of: HistoryRecorder.flushEveryTicks) { await recorder.waitForQueuedWork() }
        }
        let oldest = try #require(recorder.pending.oldestStart)
        let newest = try #require(recorder.pending.newestStart)
        #expect(newest - oldest <= HistoryRecorder.maxBufferedSeconds)
        #expect(await store.accepted.isEmpty)

        await store.setFailing(false)
        await recorder.flush()
        let accepted = await store.accepted
        #expect(!accepted.isEmpty)
        #expect(accepted.allSatisfy { $0.point.time >= clock.now - HistoryRecorder.maxBufferedSeconds })
        #expect(recorder.pending.isEmpty)
    }

    /// A write that hangs neither fails nor finishes, so only a cap on every tick bounds the buffer.
    @Test func bufferIsCappedWhileAWriteHangs() async throws {
        let clock = ManualClock(now: recorderTestStart)
        let source = FakeSource()
        let store = GatedStore(firstWriteFails: false)
        let recorder = HistoryRecorder(sources: [source], store: store, clock: clock.historyClock, isEnabled: true)
        for index in 0..<400 {
            if index > 0 { clock.advance(by: 2) }
            source.enqueue(upload(1))
            await recorder.tick()
            if index + 1 == HistoryRecorder.flushEveryTicks {
                while !store.isWriteInFlight { await Task.yield() }
            }
        }
        let oldest = try #require(recorder.pending.oldestStart)
        let newest = try #require(recorder.pending.newestStart)
        #expect(newest - oldest <= HistoryRecorder.maxBufferedSeconds)
        store.openGate()
        await recorder.waitForQueuedWork()
        #expect(!store.gateTimedOut)
    }

    @Test func disablingDeletesHistoryAndStopsRecording() async throws {
        try await withTemporaryDirectory { directory in
            let clock = ManualClock(now: recorderTestStart)
            let source = FakeSource()
            let (recorder, store) = try makeRecorder(directory, clock: clock, source: source)
            await recorder.record(15, source: source, clock: clock)
            await recorder.waitForQueuedWork()
            #expect(try await !storedPoints(store).isEmpty)
            await recorder.setEnabled(false)
            #expect(!recorder.isEnabled)
            clock.advance(by: 2)
            await recorder.record(20, source: source, clock: clock)
            await recorder.flush()
            #expect(!FileManager.default.fileExists(atPath: historyFile(in: directory).path))
            await #expect(throws: HistoryStoreError.self) { try await storedPoints(store) }
            let result = await recorder.points(seriesKeys: [uploadKey], range: .hour)
            #expect(result.failure == .off)
        }
    }

    @Test func clearDropsBufferedBuckets() async throws {
        try await withTemporaryDirectory { directory in
            let clock = ManualClock(now: recorderTestStart)
            let source = FakeSource()
            let (recorder, store) = try makeRecorder(directory, clock: clock, source: source)
            await recorder.record(5, source: source, clock: clock)
            await recorder.clear()
            await recorder.flush()
            #expect(try await storedPoints(store).isEmpty)
        }
    }

    @Test func pointsFlushesFirstAndLimitsToTheRange() async throws {
        try await withTemporaryDirectory { directory in
            let clock = ManualClock(now: recorderTestStart)
            let source = FakeSource()
            let (recorder, store) = try makeRecorder(directory, clock: clock, source: source)
            // The last tick is at start + 4. This row survives the hour tier's trim (one bucket of
            // margin) but lies just outside the hour window.
            let oldTime = recorderTestStart + 4 - 3_602
            let old = HistoryPoint(time: oldTime, min: 7, average: 7, max: 7, count: 1)
            try await store.write(
                [SeriesBucket(seriesKey: uploadKey, point: old)], flushedThrough: oldTime, now: oldTime)
            await recorder.record(3, source: source, clock: clock)
            let result = await recorder.points(seriesKeys: [uploadKey], range: .hour)
            #expect(result.success?[uploadKey]?.map(\.max) == [1, 1, 1])
            #expect(try await storedPoints(store).count == 4)
        }
    }

    @Test func noStoreMeansUnavailable() async {
        let source = FakeSource()
        let recorder = HistoryRecorder(
            sources: [source], store: nil, clock: ManualClock(now: recorderTestStart).historyClock, isEnabled: true)
        #expect(!recorder.isAvailable)
        await recorder.tick()
        let result = await recorder.points(seriesKeys: [uploadKey], range: .hour)
        #expect(result.failure == .unavailable)
    }
}

extension Result {
    var success: Success? {
        guard case .success(let value) = self else { return nil }
        return value
    }

    var failure: Failure? {
        guard case .failure(let error) = self else { return nil }
        return error
    }
}
