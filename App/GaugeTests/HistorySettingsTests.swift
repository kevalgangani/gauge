import AppKit
import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import HistoryKit
import Testing

@testable import Gauge

/// Pins the History settings: "Keep history" persists and reaches the recorder, which opens the
/// store only while history is on and deletes its files when it is turned off, and Clear History
/// clears the store.
@MainActor
@Suite(.serialized)
final class HistorySettingsTests {
    private let defaults = TestDefaults().defaults
    private let settings: SettingsStore
    private let store = CountingHistoryStore()
    private let opens = OpenCounter()

    init() throws {
        settings = SettingsStore(defaults: defaults)
    }

    /// A model whose recorder starts with history `isOn` and opens `store` when asked.
    private func makeModel(historyOn isOn: Bool) -> SettingsModel {
        settings.keepsHistory = isOn
        let sampler = Sampler()
        let store = store
        let opens = opens
        let recorder = HistoryRecorder(sources: [], isEnabled: isOn) {
            await opens.increment()
            return store
        }
        return SettingsModel(
            features: [], settings: settings, sampler: sampler,
            controller: StatusBarController(features: [], settings: settings, sampler: sampler),
            historyRecorder: recorder)
    }

    @Test func keepsHistoryStartsFromTheStore() {
        #expect(makeModel(historyOn: true).keepsHistory)
        #expect(!makeModel(historyOn: false).keepsHistory)
    }

    @Test func historyIsUnavailableWhileOffAndTheStoreIsNeverOpened() async {
        let model = makeModel(historyOn: false)
        await model.historyWork?.value
        #expect(!model.isHistoryAvailable)
        #expect(await opens.value == 0)
    }

    @Test func turningHistoryOnPersistsAndOpensTheStore() async {
        let model = makeModel(historyOn: false)

        model.keepsHistory = true
        await model.historyWork?.value

        #expect(settings.keepsHistory)
        #expect(model.isHistoryAvailable)
        #expect(await opens.value == 1)
    }

    @Test func turningHistoryOffPersistsAndDeletesTheFiles() async {
        let model = makeModel(historyOn: false)
        model.keepsHistory = true

        model.keepsHistory = false
        await model.historyWork?.value

        #expect(!settings.keepsHistory)
        #expect(!model.isHistoryAvailable)
        #expect(await store.deleteCount == 1)
    }

    @Test func clearHistoryClearsTheStore() async {
        let model = makeModel(historyOn: false)
        model.keepsHistory = true

        model.clearHistory()
        await model.historyWork?.value

        #expect(await store.clearCount == 1)
        #expect(await store.deleteCount == 0)
    }
}

/// Counts how often the recorder opened its store.
private actor OpenCounter {
    private(set) var value = 0
    func increment() { value += 1 }
}

/// Pins the quit flow's timeout: Gauge quits even when the final flush hangs.
@MainActor
struct RunWithTimeoutTests {
    @Test func finishedOperationReportsTrue() async {
        var ran = false
        let finished = await runWithTimeout(.seconds(2)) { ran = true }
        #expect(finished)
        #expect(ran)
    }

    @Test func hungOperationGivesUpAfterTheTimeout() async {
        let start = ContinuousClock.now
        // An unstructured task ignores the caller's cancellation, like a flush in flight.
        let finished = await runWithTimeout(.milliseconds(100)) {
            await Task { try? await Task.sleep(for: .seconds(5)) }.value
        }
        #expect(!finished)
        #expect(ContinuousClock.now - start < .seconds(2))
    }
}

/// Pins that quitting replies exactly once, even when asked again while the flush is pending.
@MainActor
struct TerminationFlushTests {
    @Test func repliesOnceAfterTheFlush() async {
        let flush = TerminationFlush(timeout: .seconds(2))
        var flushes = 0
        var replies = 0
        let finished = AsyncStream.makeStream(of: Void.self)
        let operation: @MainActor () async -> Void = { flushes += 1 }
        let reply: @MainActor () -> Void = {
            replies += 1
            finished.continuation.yield()
        }

        #expect(flush.begin(flush: operation, reply: reply) == .terminateLater)
        #expect(flush.begin(flush: operation, reply: reply) == .terminateLater)
        for await _ in finished.stream { break }

        #expect(flushes == 1)
        #expect(replies == 1)
    }
}

/// A store that counts `clear` and `deleteFiles` calls and keeps nothing.
private actor CountingHistoryStore: HistoryStoring {
    private(set) var clearCount = 0
    private(set) var deleteCount = 0

    func write(_ buckets: [SeriesBucket], flushedThrough: Int64, now: Int64) {}
    func points(seriesKeys: [String], range: HistoryRange, from start: Int64, to end: Int64)
        -> [String: [HistoryPoint]]
    { [:] }
    func purge(after now: Int64) {}
    func lastWriteTime() -> Int64? { nil }
    func clear() { clearCount += 1 }
    func deleteFiles() { deleteCount += 1 }
}
