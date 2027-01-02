import Foundation
import GaugeCore
import SQLiteKit
import os

/// One stored bucket of one series, as the recorder hands it to the store.
public struct SeriesBucket: Sendable, Equatable {
    /// The series the bucket belongs to, such as `network.upload`.
    public let seriesKey: String
    /// The bucket: its start time and readings.
    public let point: HistoryPoint

    /// Creates a bucket of `seriesKey`.
    public init(seriesKey: String, point: HistoryPoint) {
        self.seriesKey = seriesKey
        self.point = point
    }
}

/// Persistent storage for history, at every tier.
public protocol HistoryStoring: Actor {
    /// Merges tier-0 `buckets`, rolls coarser tiers up to `flushedThrough`, trims old rows and
    /// records `now` as the last write, all in one transaction.
    func write(_ buckets: [SeriesBucket], flushedThrough: Int64, now: Int64) throws
    /// Each key's points in `range`'s tier with `start <= time <= end`, in time order; [] for an unknown key.
    /// The buckets not rolled up yet are included, built from the finer tiers, so the coarser
    /// ranges show the latest data before their bucket closes.
    func points(seriesKeys: [String], range: HistoryRange, from start: Int64, to end: Int64) throws
        -> [String: [HistoryPoint]]
    /// Deletes rows after `now` in every tier and pulls the watermarks back (for a clock moved back).
    func purge(after now: Int64) throws
    /// The `now` of the last write, or nil if nothing was written since the store was created or cleared.
    func lastWriteTime() throws -> Int64?
    /// Deletes all history: deletes the database's files and starts an empty one.
    func clear() throws
    /// Closes the store and deletes its files (spec §5.8: history turned off). The store can't be
    /// used afterwards; open a new one to record again.
    func deleteFiles() throws
}

/// The SQLite history store (spec §5.2, §5.3 and §5.7).
public actor HistoryStore: HistoryStoring {
    /// The schema version this build reads and writes.
    public static let currentSchemaVersion: Int32 = 1
    /// The database's file name inside the history directory.
    public static let fileName = "History.sqlite"
    /// Where a database written by a newer Gauge is moved, so an upgrade can find it again.
    public static let unsupportedFileName = "History.unsupported.sqlite"

    private static let logger = Log.logger(category: "history")
    /// The tiers built by rolling up the next finer one, finest first.
    private static let rolledUpRanges = HistoryRange.allCases.filter { $0.finer != nil }

    private let fileURL: URL
    private var database: SQLiteDatabase?
    private var seriesIDs: [String: Int64] = [:]
    /// True after `deleteFiles`: the store stays closed instead of creating the file again.
    private var isDeleted = false
    /// A failure the next call raises before touching SQLite; set only by tests.
    private var injectedFault: HistoryStoreError?

    /// Opens or creates the store; replaces a corrupt file and moves a newer one aside (logged).
    /// Throws `HistoryStoreError` only if even a fresh store can't be created.
    ///
    /// This does disk I/O (opening the file, `quick_check` and any migration), so create the
    /// store off the main actor.
    public init(directory: URL) throws {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            throw HistoryStoreError.cantOpen(error.localizedDescription)
        }
        fileURL = directory.appendingPathComponent(Self.fileName)
        database = try HistoryFiles.openDatabase(at: fileURL)
    }

    public func write(_ buckets: [SeriesBucket], flushedThrough: Int64, now: Int64) throws {
        try guarded { database in
            try database.transaction {
                try upsertTierZero(buckets, in: database)
                try rollUp(flushedThrough: flushedThrough, in: database)
                for range in HistoryRange.allCases {
                    let delete = try database.prepare("DELETE FROM sample WHERE tier = ? AND t < ?")
                    try delete.bind(Int64(range.id), at: 1)
                    try delete.bind(Downsampler.trimCutoff(for: range, now: now), at: 2)
                    try delete.step()
                }
                try setMeta(HistorySchema.lastWriteKey, now, in: database)
            }
        }
    }

    public func points(seriesKeys: [String], range: HistoryRange, from start: Int64, to end: Int64) throws
        -> [String: [HistoryPoint]]
    {
        try guarded { database in
            var result: [String: [HistoryPoint]] = [:]
            for key in seriesKeys {
                guard let id = try seriesID(for: key, creating: false, in: database) else {
                    result[key] = []
                    continue
                }
                result[key] = try points(series: id, range: range, from: start, to: end, in: database)
            }
            return result
        }
    }

    /// `range`'s points of `series` with `start <= time <= end`, in time order: its stored rows,
    /// then the buckets not rolled up yet (from the tier's watermark on), built from the finer
    /// tier the same way, so a coarse range shows the latest data before its bucket closes.
    private func points(
        series: Int64, range: HistoryRange, from start: Int64, to end: Int64, in database: SQLiteDatabase
    )
        throws -> [HistoryPoint]
    {
        let stored = try storedPoints(series: series, tier: range, from: start, to: end, in: database)
        guard let finer = range.finer else { return stored }
        let watermark = try meta(HistorySchema.watermarkKey(range), in: database) ?? .min
        let finerPoints = try points(series: series, range: finer, from: max(watermark, start), to: end, in: database)
        return Downsampler.withOpenBuckets(stored, finer: finerPoints, range: range, from: start, to: end)
    }

    /// `tier`'s stored rows of `series` with `start <= t <= end`, in time order.
    private func storedPoints(
        series: Int64, tier: HistoryRange, from start: Int64, to end: Int64, in database: SQLiteDatabase
    )
        throws -> [HistoryPoint]
    {
        let select = try database.prepare(
            """
            SELECT t, min, avg, max, n FROM sample
            WHERE tier = ? AND series = ? AND t >= ? AND t <= ? ORDER BY t
            """)
        try select.bind(Int64(tier.id), at: 1)
        try select.bind(series, at: 2)
        try select.bind(start, at: 3)
        try select.bind(end, at: 4)
        var points: [HistoryPoint] = []
        while try select.step() { points.append(Self.point(from: select, offset: 0)) }
        return points
    }

    public func purge(after now: Int64) throws {
        try guarded { database in
            try database.transaction {
                let delete = try database.prepare("DELETE FROM sample WHERE t > ?")
                try delete.bind(now, at: 1)
                try delete.step()
                // Pull each watermark back to the start of the bucket holding `now`, so that bucket
                // is rebuilt from the finer rows that remain.
                for range in Self.rolledUpRanges {
                    let key = HistorySchema.watermarkKey(range)
                    if let watermark = try meta(key, in: database), watermark > range.bucketStart(now) {
                        try setMeta(key, range.bucketStart(now), in: database)
                    }
                }
                if let last = try meta(HistorySchema.lastWriteKey, in: database), last > now {
                    try setMeta(HistorySchema.lastWriteKey, now, in: database)
                }
            }
            Self.logger.notice("History after \(now, privacy: .public) purged after the clock moved back")
        }
    }

    public func lastWriteTime() throws -> Int64? {
        try guarded { database in try meta(HistorySchema.lastWriteKey, in: database) }
    }

    public func clear() throws {
        close()
        isDeleted = false
        try HistoryFiles.removeFiles(of: fileURL)
        database = try HistoryFiles.freshDatabase(at: fileURL)
    }

    public func deleteFiles() throws {
        close()
        isDeleted = true
        try HistoryFiles.removeFiles(of: fileURL)
    }

    /// Deletes the history files in `directory` without opening them, for when no store is open
    /// (it couldn't be opened, or history was off at launch). Throws if a file stays on disk.
    /// This touches the disk, so call it off the main actor.
    public static func deleteFiles(in directory: URL) throws {
        try HistoryFiles.removeFiles(of: directory.appendingPathComponent(fileName))
    }

    private func close() {
        database?.close()
        database = nil
        // The ids are gone with the rows; a cached id would point new rows at a missing series.
        seriesIDs = [:]
    }

    // MARK: - Writing

    private func upsertTierZero(_ buckets: [SeriesBucket], in database: SQLiteDatabase) throws {
        let upsert = try database.prepare(
            """
            INSERT INTO sample(tier, series, t, min, avg, max, n) VALUES (0, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(tier, series, t) DO UPDATE SET
                min = min(min, excluded.min), max = max(max, excluded.max),
                avg = (avg * n + excluded.avg * excluded.n) / (n + excluded.n), n = n + excluded.n
            """)
        let valid = buckets.filter { Self.isStorable($0.point) }
        if valid.count < buckets.count {
            Self.logger.error(
                "Skipped \(buckets.count - valid.count, privacy: .public) non-finite or empty history buckets")
        }
        for bucket in valid {
            guard let id = try seriesID(for: bucket.seriesKey, creating: true, in: database) else { continue }
            try Self.bind(bucket.point, series: id, to: upsert)
            try upsert.step()
            try upsert.reset()
        }
    }

    /// Rebuilds each coarser tier's buckets in `[watermark, horizon)` from the next finer tier.
    private func rollUp(flushedThrough: Int64, in database: SQLiteDatabase) throws {
        let horizons = Downsampler.horizons(flushedThrough: flushedThrough)
        let replace = try database.prepare(
            "INSERT OR REPLACE INTO sample(tier, series, t, min, avg, max, n) VALUES (?, ?, ?, ?, ?, ?, ?)")
        for range in Self.rolledUpRanges {
            guard let finer = range.finer, let horizon = horizons[range] else { continue }
            let key = HistorySchema.watermarkKey(range)
            let watermark = try meta(key, in: database) ?? .min
            guard horizon > watermark else { continue }
            for (series, rows) in try finerRows(tier: finer, from: watermark, to: horizon, in: database) {
                for point in Downsampler.rollUp(rows, to: range) {
                    try replace.bind(Int64(range.id), at: 1)
                    try Self.bind(point, series: series, to: replace, firstIndex: 2)
                    try replace.step()
                    try replace.reset()
                }
            }
            try setMeta(key, horizon, in: database)
        }
    }

    /// `tier`'s rows with `start <= t < end`, grouped by series id.
    private func finerRows(tier: HistoryRange, from start: Int64, to end: Int64, in database: SQLiteDatabase) throws
        -> [Int64: [HistoryPoint]]
    {
        let select = try database.prepare(
            "SELECT series, t, min, avg, max, n FROM sample WHERE tier = ? AND t >= ? AND t < ? ORDER BY series, t")
        try select.bind(Int64(tier.id), at: 1)
        try select.bind(start, at: 2)
        try select.bind(end, at: 3)
        var rows: [Int64: [HistoryPoint]] = [:]
        while try select.step() {
            rows[select.int64(at: 0), default: []].append(Self.point(from: select, offset: 1))
        }
        return rows
    }

    /// The id of series `key`, inserting it when `creating`; cached after the first lookup.
    private func seriesID(for key: String, creating: Bool, in database: SQLiteDatabase) throws -> Int64? {
        if let id = seriesIDs[key] { return id }
        let select = try database.prepare("SELECT id FROM series WHERE key = ?")
        try select.bind(key, at: 1)
        var id = try select.step() ? select.int64(at: 0) : nil
        if id == nil, creating {
            let insert = try database.prepare("INSERT INTO series(key) VALUES (?) RETURNING id")
            try insert.bind(key, at: 1)
            id = try insert.step() ? insert.int64(at: 0) : nil
        }
        if let id { seriesIDs[key] = id }
        return id
    }

    private func meta(_ key: String, in database: SQLiteDatabase) throws -> Int64? {
        let select = try database.prepare("SELECT value FROM meta WHERE key = ?")
        try select.bind(key, at: 1)
        return try select.step() ? select.int64(at: 0) : nil
    }

    private func setMeta(_ key: String, _ value: Int64, in database: SQLiteDatabase) throws {
        let upsert = try database.prepare(
            "INSERT INTO meta(key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value")
        try upsert.bind(key, at: 1)
        try upsert.bind(value, at: 2)
        try upsert.step()
    }

    /// SQLite stores NaN as NULL, and an empty bucket would divide by zero when merged.
    private static func isStorable(_ point: HistoryPoint) -> Bool {
        point.count >= 1 && point.min.isFinite && point.average.isFinite && point.max.isFinite
    }

    private static func bind(
        _ point: HistoryPoint, series: Int64, to statement: SQLiteStatement, firstIndex: Int32 = 1
    ) throws {
        try statement.bind(series, at: firstIndex)
        try statement.bind(point.time, at: firstIndex + 1)
        try statement.bind(point.min, at: firstIndex + 2)
        try statement.bind(point.average, at: firstIndex + 3)
        try statement.bind(point.max, at: firstIndex + 4)
        try statement.bind(Int64(point.count), at: firstIndex + 5)
    }

    /// Reads `t, min, avg, max, n` starting at column `offset`.
    private static func point(from statement: SQLiteStatement, offset: Int32) -> HistoryPoint {
        HistoryPoint(
            time: statement.int64(at: offset), min: statement.double(at: offset + 1),
            average: statement.double(at: offset + 2), max: statement.double(at: offset + 3),
            count: Int(statement.int64(at: offset + 4)))
    }

    // MARK: - Opening and recovery

    /// Runs `body` on the open database. Any error drops the series cache, since a rolled-back
    /// transaction may have discarded new ids; a corruption error also replaces the file.
    private func guarded<T>(_ body: (SQLiteDatabase) throws -> T) throws -> T {
        guard !isDeleted else { throw HistoryStoreError.cantOpen("The history files were deleted") }
        if self.database == nil {
            // A recovery failed to recreate the file; try once more on each call until it works.
            self.database = try HistoryFiles.openDatabase(at: fileURL)
        }
        guard let database else { throw HistoryStoreError.cantOpen("The history store is closed") }
        do {
            if let fault = injectedFault {
                injectedFault = nil
                throw fault
            }
            return try HistoryStoreError.translating { try body(database) }
        } catch {
            seriesIDs = [:]
            if let error = error as? HistoryStoreError, error.isCorruption { replaceCorruptDatabase(after: error) }
            throw error
        }
    }

    /// Makes the next call fail with `fault` as if SQLite had reported it, to test recovery.
    func injectFaultForTesting(_ fault: HistoryStoreError) {
        injectedFault = fault
    }

    private func replaceCorruptDatabase(after error: HistoryStoreError) {
        Self.logger.error("History database is damaged, starting fresh: \(String(describing: error), privacy: .public)")
        database?.close()
        database = nil
        try? HistoryFiles.removeFiles(of: fileURL)  // Logged inside.
        do {
            database = try HistoryFiles.freshDatabase(at: fileURL)
        } catch {
            Self.logger.error("Couldn't recreate the history database: \(String(describing: error), privacy: .public)")
        }
    }
}
