import GaugeCore
import Observation
import os

/// Why history couldn't be loaded.
public enum HistoryLoadFailure: Error, Sendable {
    /// The user switched history off.
    case off
    /// The store couldn't be opened or read.
    case unavailable
}

/// Collects every source's values after each sampler tick, buffers them in 2-second buckets and
/// writes them to the store every 30 seconds (spec §5.3, §5.5 and §5.6).
///
/// Every store call is an `await`ed call on the store's actor, so the main actor never waits on
/// SQLite. Store calls run one at a time, in the order they were asked for.
///
/// The store is opened only while history is on: when recording starts or history is turned on.
/// Turning history off deletes the store's files and lets it go (spec §5.8). Observable, so views
/// follow `isEnabled` and `isAvailable`.
@MainActor
@Observable
public final class HistoryRecorder {
    /// Ticks between flushes: 30 s at the default 2 s interval.
    public static let flushEveryTicks = 15
    /// The most history kept in memory while writes fail.
    public static let maxBufferedSeconds: Int64 = 600
    /// The most 2-second buckets kept in memory, as many as fill ``maxBufferedSeconds``. Counted,
    /// not timed, so a clock that jumps forward doesn't drop readings that are still to be written.
    static let maxBufferedBuckets = Int(maxBufferedSeconds / HistoryRange.hour.resolution)
    /// Clock changes up to this many seconds (such as NTP slews) are ignored.
    public static let clockJumpTolerance: Int64 = 60

    @ObservationIgnored private static let logger = Log.logger(category: "history")

    @ObservationIgnored private let sources: [any HistorySource]
    /// Whether a source's readings are kept, asked on every tick; all are by default. The app
    /// leaves out a module that samples only for an alert, with nothing in the menu bar.
    @ObservationIgnored public var isRecorded: @MainActor (any HistorySource) -> Bool = { _ in true }
    @ObservationIgnored private let clock: HistoryClock
    /// Opens the store, or returns nil (having logged why) if it can't. It must not do its disk
    /// I/O on the main actor.
    @ObservationIgnored private let openStore: @Sendable () async -> (any HistoryStoring)?
    /// Deletes the history files when no store is open, off the main actor; throws if they stay.
    @ObservationIgnored private let deleteFiles: @Sendable () async throws -> Void
    /// The open store; nil while history is off, before it has been opened, or if opening failed.
    private var store: (any HistoryStoring)?

    /// Whether history is recorded. Off means nothing is recorded and no history file exists.
    public private(set) var isEnabled: Bool
    /// Whether the store is open. False while history is off, until the store has been opened,
    /// and when it couldn't be opened.
    public var isAvailable: Bool { store != nil }

    /// Buckets not written yet.
    @ObservationIgnored private(set) var pending = PendingBuckets()
    @ObservationIgnored private var ticksSinceFlush = 0
    @ObservationIgnored private var previousTick: (wall: Int64, uptime: ContinuousClock.Instant)?
    /// The wall time of the last recorded tick; its bucket may still gain readings.
    @ObservationIgnored private var lastTickTime: Int64?
    @ObservationIgnored private var skipsNextTick = false
    /// True after a failed write until one succeeds; the buffer is capped on every tick meanwhile.
    @ObservationIgnored private var isWriteFailing = false
    /// Bumped by `clear` and by turning history off, so a flush that started before doesn't put
    /// its buckets back.
    @ObservationIgnored private(set) var generation = 0
    @ObservationIgnored private var loggedFailures: Set<String> = []
    @ObservationIgnored private var subscription: SamplerSubscription?
    /// The last queued store operation; each new one waits for it.
    @ObservationIgnored private var queueTail: Task<Void, Never>?

    /// A recorder for `sources` that calls `openStore` whenever it needs a store: when it starts
    /// with history on and each time history is turned on. Nothing is opened while history is off.
    /// Turning history off with no store open (it never opened, or failed to) calls `deleteFiles`
    /// instead, so files left by an earlier run are deleted too; it defaults to doing nothing.
    public init(
        sources: [any HistorySource], clock: HistoryClock = .system, isEnabled: Bool,
        openStore: @escaping @Sendable () async -> (any HistoryStoring)?,
        deleteFiles: @escaping @Sendable () async throws -> Void = {}
    ) {
        self.sources = sources
        self.clock = clock
        self.isEnabled = isEnabled
        self.openStore = openStore
        self.deleteFiles = deleteFiles
    }

    /// A recorder that uses `store`, already open (nil when it couldn't be opened). Turning
    /// history back on after turning it off hands out the same store again; for tests.
    convenience init(
        sources: [any HistorySource], store: (any HistoryStoring)?, clock: HistoryClock = .system,
        isEnabled: Bool
    ) {
        self.init(sources: sources, clock: clock, isEnabled: isEnabled, openStore: { store })
        self.store = store
    }

    // MARK: - Lifecycle

    /// Records after every tick of `sampler`, once its features have sampled. First purges rows
    /// written under a clock that has since moved back while Gauge wasn't running.
    public func start(sampler: Sampler) {
        subscription = sampler.subscribe(phase: .afterSample) { [weak self] in await self?.tick() }
        guard isEnabled else { return }
        let now = clock.now()
        enqueue { await self.openIfNeeded(now: now) }
    }

    /// Stops recording. Buffered buckets stay until the next flush.
    public func stop() {
        subscription?.cancel()
        subscription = nil
        previousTick = nil
    }

    /// Flushes before the Mac sleeps.
    public func systemWillSleep() async {
        await flush()
    }

    /// Skips the next tick, whose rates would average over the whole sleep.
    public func systemDidWake() {
        skipsNextTick = true
    }

    /// Turns recording on or off. On opens the store; off drops the buffer, deletes the
    /// history files and lets the store go.
    public func setEnabled(_ isOn: Bool) async {
        guard isOn != isEnabled else { return }
        isEnabled = isOn
        previousTick = nil
        if isOn {
            ticksSinceFlush = 0
            let now = clock.now()
            await serially { await self.openIfNeeded(now: now) }
        } else {
            dropBuffer()
            await serially { await self.closeAndDeleteFiles() }
        }
    }

    /// Drops the buffer and replaces the history files with an empty store. Wins over a flush
    /// already in flight.
    public func clear() async {
        dropBuffer()
        await serially {
            guard let store = self.store else { return }
            do {
                try await store.clear()
            } catch {
                self.logOnce(error, "Couldn't clear history")
            }
        }
    }

    private func dropBuffer() {
        generation += 1
        pending.removeAll()
        lastTickTime = nil
        ticksSinceFlush = 0
    }

    /// Opens the store if it isn't open, then purges rows written under a clock that has since
    /// moved back while history wasn't recorded. If history was turned off meanwhile, its files
    /// are deleted again, since opening may have created them.
    private func openIfNeeded(now: Int64) async {
        if store == nil { store = await openStore() }
        guard isEnabled else { return await closeAndDeleteFiles() }
        guard let store else { return }
        await purgeIfWrittenInTheFuture(store, now: now)
    }

    /// Deletes the history files, even if history was turned back on after asking: turning it
    /// off always deletes what was recorded before, and the open queued after this starts afresh.
    /// With no store open, deletes whatever files an earlier run left. A failure is logged and
    /// history stays off.
    private func closeAndDeleteFiles() async {
        let store = self.store
        self.store = nil
        do {
            if let store {
                try await store.deleteFiles()
            } else {
                try await deleteFiles()
            }
        } catch {
            logOnce(error, "Couldn't delete the history files")
        }
    }

    // MARK: - Recording

    /// Reads every source, folds the values into the open buckets and queues a flush every 15
    /// ticks. It never waits for the store, so a slow disk can't hold up the sampler.
    func tick() async {
        guard isEnabled, store != nil else { return }
        let now = clock.now()
        let uptime = clock.uptime()
        let movedBack = clockMovedBack(now: now, uptime: uptime)
        previousTick = (now, uptime)
        // Always ask, so a skipped tick's values aren't handed out again on the next one, nor a
        // left out source's once it is recorded.
        let values = sources.flatMap { source in
            let values = source.historyValues()
            return isRecorded(source) ? values : []
        }
        if movedBack { purgeAfterClockMovedBack(to: now) }
        guard isEnabled else { return }
        if skipsNextTick {
            skipsNextTick = false
            return
        }
        pending.add(values, at: now)
        if isWriteFailing { pending.dropOlder(than: now - Self.maxBufferedSeconds) }
        // Always, by count: a write that hangs never reports a failure, and the buffer would
        // grow for as long as it does.
        pending.keepNewest(Self.maxBufferedBuckets)
        lastTickTime = now
        ticksSinceFlush += 1
        if ticksSinceFlush >= Self.flushEveryTicks {
            ticksSinceFlush = 0
            enqueue { await self.performFlush() }
        }
    }

    /// Writes every buffered bucket, including the open bucket's partial contents.
    public func flush() async {
        await serially { await self.performFlush() }
    }

    private func performFlush() async {
        guard isEnabled, let store else { return }
        let now = clock.now()
        let generation = self.generation
        let buckets = pending.drain(through: now)
        let flushedThrough = flushedThrough(now: now)
        ticksSinceFlush = 0
        do {
            try await store.write(buckets, flushedThrough: flushedThrough, now: now)
            isWriteFailing = false
        } catch {
            // A clear while the write was in flight wins: its buckets are gone for good.
            guard generation == self.generation else { return }
            isWriteFailing = true
            pending.restore(buckets)
            // Trim against the clock as it is now: it may have moved back while the write was in
            // flight, making some restored buckets lie in the future.
            let current = clock.now()
            pending.dropNewer(than: current)
            pending.dropOlder(than: current - Self.maxBufferedSeconds)
            logOnce(error, "Couldn't write history; keeping up to 10 minutes in memory")
        }
    }

    /// The start of the last tick's bucket, which may still gain readings (or of `now`'s, if
    /// earlier). Everything older has just been drained into this write, and anything still
    /// pending starts after `now`. Coarser tiers roll up only before this, so a reading that lands
    /// in a bucket after it was written still reaches them.
    private func flushedThrough(now: Int64) -> Int64 {
        HistoryRange.hour.bucketStart(min(lastTickTime ?? now, now))
    }

    // MARK: - Reading

    /// Each key's points in `range`'s window, `[now - retention, now]`, after a flush.
    public func points(seriesKeys: [String], range: HistoryRange) async
        -> Result<[String: [HistoryPoint]], HistoryLoadFailure>
    {
        guard isEnabled else { return .failure(.off) }
        await flush()
        return await serially {
            guard self.isEnabled else { return .failure(.off) }
            guard let store = self.store else { return .failure(.unavailable) }
            let now = self.clock.now()
            do {
                let points = try await store.points(
                    seriesKeys: seriesKeys, range: range, from: now - range.retention, to: now)
                return .success(points)
            } catch {
                self.logOnce(error, "Couldn't read history")
                return .failure(.unavailable)
            }
        }
    }

    // MARK: - Clock changes

    /// True when the wall clock fell behind the monotonic clock by more than the tolerance.
    private func clockMovedBack(now: Int64, uptime: ContinuousClock.Instant) -> Bool {
        guard let previousTick else { return false }
        let wallDelta = now - previousTick.wall
        let uptimeDelta = (uptime - previousTick.uptime).components.seconds
        return uptimeDelta - wallDelta > Self.clockJumpTolerance
    }

    private func purgeAfterClockMovedBack(to now: Int64) {
        Self.logger.notice("The clock moved back to \(now, privacy: .public); dropping later history")
        pending.dropNewer(than: now)
        lastTickTime = nil
        enqueue {
            guard let store = self.store else { return }
            await self.purge(store, after: now)
        }
    }

    private func purgeIfWrittenInTheFuture(_ store: any HistoryStoring, now: Int64) async {
        do {
            guard let last = try await store.lastWriteTime(), last > now + Self.clockJumpTolerance else { return }
            Self.logger.notice("History was last written at \(last, privacy: .public), after now; purging")
            await purge(store, after: now)
        } catch {
            logOnce(error, "Couldn't read the last history write time")
        }
    }

    private func purge(_ store: any HistoryStoring, after now: Int64) async {
        do {
            try await store.purge(after: now)
        } catch {
            logOnce(error, "Couldn't purge history after the clock moved back")
        }
    }

    // MARK: - Helpers

    /// Runs `operation` after every store operation queued before it, and returns its result.
    private func serially<T: Sendable>(_ operation: @escaping @MainActor () async -> T) async -> T {
        let previous = queueTail
        let task = Task { @MainActor in
            await previous?.value
            return await operation()
        }
        queueTail = Task { @MainActor in _ = await task.value }
        return await task.value
    }

    /// Waits for every queued store operation; for tests.
    func waitForQueuedWork() async {
        await serially {}
    }

    /// Queues `operation` without waiting for it.
    private func enqueue(_ operation: @escaping @MainActor () async -> Void) {
        let previous = queueTail
        queueTail = Task { @MainActor in
            await previous?.value
            await operation()
        }
    }

    /// Logs `error` the first time an error of its kind is seen.
    private func logOnce(_ error: any Error, _ message: StaticString) {
        let kind = Self.kind(of: error)
        guard loggedFailures.insert(kind).inserted else { return }
        Self.logger.error("\(message, privacy: .public): \(String(describing: error), privacy: .public)")
    }

    private static func kind(of error: any Error) -> String {
        if case .sqlite(let code, _) = error as? HistoryStoreError { return "sqlite.\(code & 0xFF)" }
        return String(reflecting: type(of: error))
    }
}
