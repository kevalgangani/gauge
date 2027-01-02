import GaugeCore
import SQLiteKit

/// The history database's schema (spec §5.2) and its version handling (spec §5.7).
enum HistorySchema {
    /// The schema version this build writes.
    static let version = HistoryStore.currentSchemaVersion

    /// Connection settings, applied every time the file is opened.
    static let pragmas = """
        PRAGMA journal_mode = WAL;
        PRAGMA synchronous = NORMAL;
        PRAGMA busy_timeout = 2000;
        """

    /// Schema v1.
    static let createV1 = """
        CREATE TABLE IF NOT EXISTS series(id INTEGER PRIMARY KEY, key TEXT NOT NULL UNIQUE);
        CREATE TABLE IF NOT EXISTS sample(tier INTEGER NOT NULL, series INTEGER NOT NULL, t INTEGER NOT NULL,
                                          min REAL NOT NULL, avg REAL NOT NULL, max REAL NOT NULL,
                                          n INTEGER NOT NULL, PRIMARY KEY (tier, series, t)) WITHOUT ROWID;
        CREATE TABLE IF NOT EXISTS meta(key TEXT PRIMARY KEY, value INTEGER NOT NULL) WITHOUT ROWID;
        """

    /// The `meta` key holding the time of the last write.
    static let lastWriteKey = "lastWrite"

    /// The `meta` key holding `range`'s rollup watermark: rows before it are final.
    static func watermarkKey(_ range: HistoryRange) -> String { "rollup.\(range.id)" }

    /// What opening found.
    enum OpenResult: Equatable {
        /// The schema is current (created or migrated if needed).
        case ready
        /// A newer Gauge wrote this file; it must be moved aside.
        case newer(Int32)
    }

    /// Reads the version, applies the pragmas, checks integrity and brings the schema up to date.
    ///
    /// Throws a corruption error when `quick_check` isn't `ok`.
    static func open(_ database: SQLiteDatabase) throws -> OpenResult {
        // Read the version before the pragmas, so a newer file is left exactly as it was.
        let stored = Int32(try database.scalarInteger("PRAGMA user_version") ?? 0)
        if stored > version { return .newer(stored) }
        try database.execute(pragmas)
        let check = try database.scalarText("PRAGMA quick_check") ?? ""
        guard check == "ok" else {
            throw HistoryStoreError.corruption("quick_check: \(check)")
        }
        if stored < version { try migrate(database, from: stored) }
        try verifyColumns(database)
        return .ready
    }

    /// Each table's columns in schema v1, in order.
    static let columns = [
        "series": ["id", "key"],
        "sample": ["tier", "series", "t", "min", "avg", "max", "n"],
        "meta": ["key", "value"],
    ]

    /// Throws a corruption error when a table is missing or has other columns, such as a file
    /// that already had its own `sample` table, so the store replaces it instead of failing forever.
    private static func verifyColumns(_ database: SQLiteDatabase) throws {
        for (table, expected) in columns {
            let statement = try database.prepare("SELECT name FROM pragma_table_info(?) ORDER BY cid")
            try statement.bind(table, at: 1)
            var found: [String] = []
            while try statement.step() { found.append(statement.text(at: 0)) }
            guard found == expected else {
                throw HistoryStoreError.corruption("table \(table) has columns \(found), expected \(expected)")
            }
        }
    }

    /// Runs every migration after `stored` in one transaction, then records the version.
    private static func migrate(_ database: SQLiteDatabase, from stored: Int32) throws {
        try database.transaction {
            if stored < 1 { try database.execute(createV1) }
            try database.execute("PRAGMA user_version = \(version)")
        }
    }
}
