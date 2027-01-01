import Foundation
import SQLiteKit

/// The tables of the clipboard history, and what is done when its file is opened.
///
/// The names of the tables and columns are saved for good: changing one needs a new version.
enum ClipSchema {
    /// The version this build writes.
    static let version: Int64 = 1

    /// Settings of the connection, applied every time the file is opened. What is deleted is overwritten, as far as
    /// SQLite does that; see ``ClipStore/rewrite()``. Its temporary files would be outside the store's folder, so
    /// they are in memory.
    private static let pragmas = """
        PRAGMA journal_mode = WAL;
        PRAGMA synchronous = NORMAL;
        PRAGMA checkpoint_fullfsync = ON;
        PRAGMA busy_timeout = 2000;
        PRAGMA secure_delete = ON;
        PRAGMA foreign_keys = ON;
        PRAGMA temp_store = MEMORY;
        """

    /// Version 1. With AUTOINCREMENT the number of a deleted item isn't used again, so what comes late for it,
    /// such as the text in its picture, can't reach another one. What a list reads is before what can be long.
    ///
    /// - `clips.position`: the highest is the newest.
    /// - `clips.staysShown`: the user said that it isn't to be hidden.
    /// - `clips.text`: the whole text, unless the first form is exactly that.
    /// - `forms.file`: the file the data is in, when it is too large for the table.
    /// - `clips.indexBytes`: about how much room the item takes in `search`.
    /// - `meta`: what the store has to remember, such as ``oweRewrite(since:in:)``.
    /// - `search`: a row for every item that isn't hidden, with the item's `id` as its `rowid`.
    private static let createV1 = """
        CREATE TABLE IF NOT EXISTS collections(
            id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, color TEXT NOT NULL);
        CREATE TABLE IF NOT EXISTS clips(
            id INTEGER PRIMARY KEY AUTOINCREMENT, digest BLOB NOT NULL UNIQUE, position INTEGER NOT NULL,
            kind TEXT NOT NULL, date REAL NOT NULL, isPinned INTEGER NOT NULL DEFAULT 0,
            collection INTEGER REFERENCES collections(id) ON DELETE SET NULL,
            isSecret INTEGER NOT NULL DEFAULT 0, staysShown INTEGER NOT NULL DEFAULT 0,
            hasStyles INTEGER NOT NULL DEFAULT 0, byteCount INTEGER NOT NULL DEFAULT 0,
            characterCount INTEGER NOT NULL DEFAULT 0, width REAL, height REAL, sourceID TEXT, sourceName TEXT,
            isOtherDevice INTEGER NOT NULL DEFAULT 0, name TEXT, excerpt TEXT NOT NULL DEFAULT '', imageText TEXT,
            text TEXT, indexBytes INTEGER NOT NULL DEFAULT 0);
        CREATE TABLE IF NOT EXISTS meta(key TEXT PRIMARY KEY, value INTEGER NOT NULL);
        CREATE TABLE IF NOT EXISTS forms(
            clip INTEGER NOT NULL REFERENCES clips(id) ON DELETE CASCADE, ordinal INTEGER NOT NULL,
            type TEXT NOT NULL, data BLOB, file TEXT, PRIMARY KEY (clip, ordinal));
        CREATE TABLE IF NOT EXISTS previews(
            clip INTEGER PRIMARY KEY REFERENCES clips(id) ON DELETE CASCADE, state TEXT NOT NULL, title TEXT,
            site TEXT NOT NULL, imageFile TEXT, iconFile TEXT, tries INTEGER NOT NULL, byteCount INTEGER NOT NULL);
        CREATE VIRTUAL TABLE IF NOT EXISTS search USING fts5(content, tokenize='trigram');
        """

    /// Each table with its columns in version 1, in order. A table is after those it refers to.
    private static let tables: KeyValuePairs = [
        "collections": ["id", "name", "color"],
        "clips": [
            "id", "digest", "position", "kind", "date", "isPinned", "collection", "isSecret", "staysShown",
            "hasStyles", "byteCount", "characterCount", "width", "height", "sourceID", "sourceName", "isOtherDevice",
            "name", "excerpt", "imageText", "text", "indexBytes",
        ],
        "forms": ["clip", "ordinal", "type", "data", "file"],
        "previews": ["clip", "state", "title", "site", "imageFile", "iconFile", "tries", "byteCount"],
        "meta": ["key", "value"],
        "search": ["content"],
    ]

    /// What opening found.
    enum OpenResult: Equatable {
        /// The tables are there and can be used.
        case ready
        /// A newer Gauge wrote this file; it must be moved aside.
        case newer(Int64)
    }

    /// Checks the file and brings its tables up to date. Throws a corruption error when it is damaged or has
    /// other tables of these names.
    static func open(_ database: SQLiteDatabase) throws -> OpenResult {
        // The version comes before the pragmas, so a newer file is left exactly as it was.
        let stored = try database.scalarInteger("PRAGMA user_version") ?? 0
        if stored > version { return .newer(stored) }
        try database.execute(pragmas)
        guard try database.scalarText("PRAGMA quick_check") == "ok" else { throw SQLiteError.corruption("") }
        if stored < version {
            try database.transaction {
                try database.execute(createV1)
                try? database.execute(erasesNothingItself)
                try database.execute("PRAGMA user_version = \(version)")
            }
        }
        do {
            for (table, columns) in tables { try check(table, has: columns, in: "main", of: database) }
            _ = try database.scalarInteger("SELECT rowid FROM search LIMIT 1")
        } catch let error as SQLiteError where error.code == 1 {
            // SQLITE_ERROR is what the index gives for itself when it can't be read at all.
            throw SQLiteError.corruption("")
        }
        // After the check: on another table of this name it would fail, as if the disk were at fault.
        try database.execute("CREATE INDEX IF NOT EXISTS clipsByPosition ON clips(position)")
        return .ready
    }

    private static func check(
        _ table: String, has columns: [String], in schema: String, of database: SQLiteDatabase
    ) throws {
        let sql = "SELECT name FROM pragma_table_info(?, ?) ORDER BY cid"
        guard try database.rows(sql, table, schema, read: { $0.text(at: 0) }) == columns else {
            throw SQLiteError.corruption("")
        }
    }

    /// Copies all but the search's index from the database at `path` to `new`, which is empty. Throws a corruption
    /// error when any of it can't be read or isn't what it should be.
    static func copyTables(from path: String, to new: SQLiteDatabase) throws {
        // not a text: SQL
        try new.run("ATTACH DATABASE ? AS old", path)
        guard try new.scalarInteger("PRAGMA old.user_version") == version else { throw SQLiteError.corruption("") }
        do {
            try new.transaction {
                for (table, columns) in tables where table != "search" {
                    try check(table, has: columns, in: "old", of: new)
                    let names = columns.joined(separator: ", ")
                    // Without its indexes: one of them may be what is damaged.
                    // not a text: SQL
                    try new.execute("INSERT INTO main.\(table)(\(names)) SELECT \(names) FROM old.\(table) NOT INDEXED")
                }
            }
        } catch let error as SQLiteError where error.code == 19 {
            // SQLITE_CONSTRAINT: a value that the table can't have had.
            throw SQLiteError.corruption("")
        }
        do {
            try new.transaction { try new.execute(copyNumbers) }
        } catch let error as SQLiteError where error.isCorruption {
            try new.transaction { try new.execute(skipNumbers) }
        }
        // not a text: SQL
        guard try new.scalarInteger("PRAGMA old.wal_checkpoint(TRUNCATE)") == 0 else {
            // Whoever replaces the old file loses its log. After a crash on the way, that must have nothing in it.
            // not a text: it is never shown
            throw SQLiteError.cantOpen("The damaged file is in use")
        }
        // not a text: SQL
        try new.execute("DETACH DATABASE old")
    }

    /// The numbers that were given out, also those of deleted items.
    private static let copyNumbers = """
        CREATE TABLE temp.numbers AS
            SELECT name, seq FROM old.sqlite_sequence
                WHERE name IN ('clips', 'collections') AND typeof(seq) = 'integer'
            UNION ALL SELECT 'clips', MAX(id) FROM main.clips
            UNION ALL SELECT 'collections', MAX(id) FROM main.collections;
        DELETE FROM main.sqlite_sequence;
        INSERT INTO main.sqlite_sequence(name, seq)
            SELECT name, MAX(seq) FROM numbers WHERE seq IS NOT NULL GROUP BY name;
        DROP TABLE numbers;
        """

    /// For when those can't be read. Deleted items may have had higher ones than any that is left, so the next are far
    /// above.
    private static let skipNumbers = """
        DELETE FROM sqlite_sequence WHERE name IN ('clips', 'collections');
        INSERT INTO main.sqlite_sequence(name, seq)
            SELECT 'clips', COALESCE(MAX(id), 0) + 1000000 FROM main.clips
            UNION ALL SELECT 'collections', COALESCE(MAX(id), 0) + 1000000 FROM main.collections;
        """

    /// Writes SQLite's log of changes to the file and empties it, as what was deleted is still in there. False when
    /// another connection is in the way.
    static func emptyLog(of database: SQLiteDatabase) throws -> Bool {
        // That it was busy is no error, but the first column of a row.
        try database.scalarInteger("PRAGMA wal_checkpoint(TRUNCATE)") == 0
    }

    /// Remembers that the file is to be rewritten and since when, in the transaction that deletes something. What was
    /// remembered before stays.
    static func oweRewrite(since date: Date, in database: SQLiteDatabase) throws {
        try database.run(
            "INSERT OR IGNORE INTO meta(key, value) VALUES ('owesRewrite', 1), ('owedSince', ?)",  // not a text: SQL
            Int64(date.timeIntervalSinceReferenceDate))
    }

    /// Whether something was deleted since the file was last rewritten.
    static let owesRewrite = "SELECT value FROM meta WHERE key = 'owesRewrite'"
    /// When that was, in seconds since 2001; nothing when all is done.
    static let owedSince = "SELECT value FROM meta WHERE key = 'owedSince'"
    /// Remembers that the user cleared the history, in the transaction that does, so the rewrite isn't put off. For
    /// how long that is owed counts from the first one.
    static func oweClearing(since date: Date, in database: SQLiteDatabase) throws {
        try database.run(
            // not a text: SQL
            "INSERT OR IGNORE INTO meta(key, value) VALUES ('owesClearing', 1), ('clearingSince', ?)",
            Int64(date.timeIntervalSinceReferenceDate))
    }

    /// Whether the user cleared the history since the file was last rewritten.
    static let owesClearing = "SELECT value FROM meta WHERE key = 'owesClearing'"
    /// When the first of them was, in seconds since 2001.
    static let clearingSince = "SELECT value FROM meta WHERE key = 'clearingSince'"
    /// Says that the file was rewritten, which settles all of these.
    static let rewritten =
        "DELETE FROM meta WHERE key IN ('owesRewrite', 'owedSince', 'owesClearing', 'clearingSince')"

    /// The random number of this database, for the notes beside it; nothing until ``identify(as:in:)``.
    static let identity = "SELECT value FROM meta WHERE key = 'database'"
    /// The ``ClipFiles/Clearing/number`` of the last clearing that is settled. It stays for good.
    static let lastClearing = "SELECT value FROM meta WHERE key = 'lastClearing'"

    /// Gives the database its number, unless it has one.
    static func identify(as number: Int64, in database: SQLiteDatabase) throws {
        // not a text: SQL
        try database.run("INSERT OR IGNORE INTO meta(key, value) VALUES ('database', ?)", number)
    }

    /// Remembers that the clearing `number` and those before are carried out, or aren't to be.
    static func settleClearing(_ number: Int64, in database: SQLiteDatabase) throws {
        // not a text: SQL
        try database.run("INSERT OR REPLACE INTO meta(key, value) VALUES ('lastClearing', ?)", number)
    }

    /// Makes the search's index anew from the texts that are there. SQLite only marks the pieces of a deleted text,
    /// and its `optimize` is quicker, but leaves them when the index is already in one part.
    static let rebuildIndex = "INSERT INTO search(search) VALUES('rebuild')"

    /// Keeps SQLite from erasing each deleted text from the index by itself. After a longer text was indexed more
    /// than once, that leaves pieces of it which nothing removes, and damages the index (SQLite 3.54). It is off
    /// unless someone turns it on, and older versions don't know it.
    private static let erasesNothingItself = "INSERT INTO search(search, rank) VALUES('secure-delete', 0)"
}
