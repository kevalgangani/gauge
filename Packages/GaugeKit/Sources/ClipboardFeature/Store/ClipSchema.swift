import SQLiteKit

/// The tables of the clipboard history, and what is done when its file is opened.
///
/// The names of the tables and columns are saved for good: changing one needs a new version.
enum ClipSchema {
    /// The version this build writes.
    static let version: Int64 = 1

    /// Settings of the connection, applied every time the file is opened. What is deleted is overwritten, and
    /// SQLite's temporary files would be outside the store's folder, so there are none.
    private static let pragmas = """
        PRAGMA journal_mode = WAL;
        PRAGMA synchronous = NORMAL;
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
            text TEXT);
        CREATE TABLE IF NOT EXISTS forms(
            clip INTEGER NOT NULL REFERENCES clips(id) ON DELETE CASCADE, ordinal INTEGER NOT NULL,
            type TEXT NOT NULL, data BLOB, file TEXT, PRIMARY KEY (clip, ordinal));
        CREATE TABLE IF NOT EXISTS previews(
            clip INTEGER PRIMARY KEY REFERENCES clips(id) ON DELETE CASCADE, state TEXT NOT NULL, title TEXT,
            site TEXT NOT NULL, imageFile TEXT, iconFile TEXT, tries INTEGER NOT NULL, byteCount INTEGER NOT NULL);
        CREATE VIRTUAL TABLE IF NOT EXISTS search USING fts5(content, tokenize='trigram');
        """

    /// Each table's columns in version 1, in order.
    private static let columns = [
        "collections": ["id", "name", "color"],
        "clips": [
            "id", "digest", "position", "kind", "date", "isPinned", "collection", "isSecret", "staysShown",
            "hasStyles", "byteCount", "characterCount", "width", "height", "sourceID", "sourceName", "isOtherDevice",
            "name", "excerpt", "imageText", "text",
        ],
        "forms": ["clip", "ordinal", "type", "data", "file"],
        "previews": ["clip", "state", "title", "site", "imageFile", "iconFile", "tries", "byteCount"],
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
                try database.execute("PRAGMA user_version = \(version)")
            }
        }
        for (table, expected) in columns {
            let sql = "SELECT name FROM pragma_table_info(?) ORDER BY cid"
            guard try database.rows(sql, table, read: { $0.text(at: 0) }) == expected else {
                throw SQLiteError.corruption("")
            }
        }
        // After the check: on another table of this name it would fail, as if the disk were at fault.
        try database.execute("CREATE INDEX IF NOT EXISTS clipsByPosition ON clips(position)")
        return .ready
    }

    /// Has the index for the search erase the pieces of a text with the text; otherwise they stay in the file.
    /// False where SQLite can't, and then ``optimizeIndex`` must be run after each deletion.
    static func erasesIndex(of database: SQLiteDatabase) -> Bool {
        (try? database.execute("INSERT INTO search(search, rank) VALUES('secure-delete', 1)")) != nil
    }

    /// Ends that, for deleting many: erasing each takes milliseconds, and ``optimizeIndex`` once does the same.
    static let stopErasingIndex = "INSERT INTO search(search, rank) VALUES('secure-delete', 0)"

    /// Writes the whole index anew, without what was deleted.
    static let optimizeIndex = "INSERT INTO search(search) VALUES('optimize')"
}
