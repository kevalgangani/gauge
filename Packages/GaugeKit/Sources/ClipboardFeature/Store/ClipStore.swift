import Foundation
import SQLiteKit

/// The clipboard history on this Mac: what was copied, the collections, and the previews of links.
///
/// Everything a call changes is in one transaction, so a call that throws has changed nothing. Files are written
/// before the row that names them and deleted after it, so a crash leaves at most files that nobody refers to, and
/// ``clean(keepsFor:limit:)`` deletes those.
actor ClipStore {
    /// The database's file name inside the store's folder.
    static let fileName = "Clipboard.sqlite"
    /// Where a database written by a newer Gauge is moved, so an upgrade can find it again.
    static let unsupportedFileName = "Clipboard.unsupported.sqlite"
    /// The most bytes of a form that are in the database; more go to a file.
    static let blobLimit = 65_536

    /// What a change leaves to do when it is saved or given up.
    struct Edit {
        /// The files it wrote, which go again if it fails.
        var written: [ClipFiles.File] = []
        /// The files nobody refers to once it is saved.
        var obsolete: [ClipFiles.File] = []
        /// Whether something that was copied was deleted, and must be gone from the file too.
        var erases = false
        /// How many items it took out of the search's index.
        var unindexed = 0
    }

    let files: ClipFiles
    let now: @Sendable () -> Date
    private var database: SQLiteDatabase?
    private var wasOpened = false
    /// Whether SQLite erases a deleted text from the search's index by itself.
    private var erasesIndex = true
    private let announcer = ClipAnnouncer()

    /// A store in `directory`, which is its own: others mustn't put anything there. Nothing is read or written
    /// until ``open()``.
    init(directory: URL, now: @escaping @Sendable () -> Date = { Date() }) {
        files = ClipFiles(directory: directory)
        self.now = now
    }

    /// Opens the history or makes an empty one. A damaged file is replaced and a newer one moved aside.
    func open() throws {
        guard database == nil else { return }
        try ClipStoreError.translating {
            try files.prepare()
            use(try files.openDatabase())
        }
        wasOpened = true
    }

    private func use(_ database: SQLiteDatabase) {
        self.database = database
        erasesIndex = ClipSchema.erasesIndex(of: database)
    }

    /// Ends the erasing by SQLite itself, as if it couldn't, to test what is done instead.
    func eraseByOptimizingForTesting() throws {
        try reading { try stopErasingIndex(in: $0) }
    }

    /// Has the index written anew at the end of a change, in place of erasing every text from it.
    func stopErasingIndex(in database: SQLiteDatabase) throws {
        guard erasesIndex else { return }
        try database.execute(ClipSchema.stopErasingIndex)
        erasesIndex = false
    }

    /// Says when something in the history changed. Changes that come while nobody looks are one.
    nonisolated func changes() -> AsyncStream<Void> { announcer.changes() }

    /// Where the picture or icon `name` of a ``LinkPreview`` is.
    nonisolated func previewFile(_ name: String) -> URL {
        files.url(of: ClipFiles.File(folder: .previews, name: name))
    }

    // MARK: Working with the database

    /// Runs `body` on the open database. When SQLite finds it damaged, an empty one takes its place.
    func reading<T>(_ body: (SQLiteDatabase) throws -> T) throws -> T {
        guard wasOpened else { throw ClipStoreError.notOpen }
        // The damaged file couldn't be replaced; try again until it works.
        if database == nil { try open() }
        guard let database else { throw ClipStoreError.notOpen }
        do {
            return try ClipStoreError.translating { try body(database) }
        } catch let error as ClipStoreError where error.isCorruption {
            replaceDatabase(after: error)
            throw error
        }
    }

    private func replaceDatabase(after error: ClipStoreError) {
        ClipFiles.logger.error(
            "The history is damaged, starting a new one: \(String(describing: error), privacy: .public)")
        database?.close()
        database = nil
        do {
            use(try ClipStoreError.translating { try files.replaceDatabase() })
        } catch {
            ClipFiles.logger.error("Couldn't make a new history: \(String(describing: error), privacy: .public)")
        }
        announcer.announce()
    }

    /// Runs `body` in a transaction, and says that something changed.
    func changing<T>(_ body: (SQLiteDatabase, inout Edit) throws -> T) throws -> T {
        var edit = Edit()
        let erasedIndex = erasesIndex
        // Also when the change failed: what SQLite goes by then may not be what the file says.
        defer { if erasedIndex, !erasesIndex, let database { erasesIndex = ClipSchema.erasesIndex(of: database) } }
        do {
            let result = try reading { database in
                try database.transaction {
                    let result = try body(database, &edit)
                    if edit.unindexed > 0, !erasesIndex { try database.execute(ClipSchema.optimizeIndex) }
                    return result
                }
            }
            files.remove(edit.obsolete)
            if edit.erases { emptyLog() }
            announcer.announce()
            return result
        } catch {
            files.remove(edit.written)
            throw error
        }
    }

    /// Empties SQLite's log of changes, where what was deleted stays until it is overwritten.
    private func emptyLog() {
        do {
            try reading { try $0.execute("PRAGMA wal_checkpoint(TRUNCATE)") }
        } catch {
            ClipFiles.logger.error("Couldn't empty the log: \(String(describing: error), privacy: .public)")
        }
    }

    // MARK: Saving and reading

    /// Saves `copied` in front of all others. What is there already moves to the front with the new date, forms and
    /// source. It keeps its name, pin, collection, image text and preview, and stays shown if the user said so.
    func save(_ copied: Copied) throws -> Clip {
        try changing { database, edit in
            let found = try database.rows("SELECT id FROM clips WHERE digest = ?", copied.digest) { $0.int64(at: 0) }
            let id: Int64
            if let first = found.first {
                id = first
            } else {
                try database.run(
                    "INSERT INTO clips(digest, position, kind, date) VALUES (?, 0, ?, 0)", copied.digest,
                    copied.kind.rawValue)
                id = try database.scalarInteger("SELECT last_insert_rowid()") ?? 0
            }
            try setContent(copied, of: id, in: database, &edit)
            try database.run(
                """
                UPDATE clips SET sourceID = ?, sourceName = ?, isOtherDevice = ?,
                    isSecret = isSecret OR (? AND NOT staysShown) WHERE id = ?
                """, copied.source.bundleID, copied.source.name, copied.source.isOtherDevice, copied.isSecret, id)
            try moveToFront(id, in: database)
            try index(id, text: copied.text, in: database, &edit)
            return try existing(id, in: database)
        }
    }

    /// The item `id`; nil when it was deleted.
    func clip(_ id: Int64) throws -> Clip? {
        try reading { try clip(id, in: $0) }
    }

    /// All that was copied as `id`, as it was; nil when the item or its file is gone.
    func content(_ id: Int64) throws -> Copied? {
        try reading { database in
            guard let clip = try clip(id, in: database), let forms = try forms(of: id, in: database) else { return nil }
            return try database.rows("SELECT text, digest FROM clips WHERE id = ?", id) { row in
                Copied(
                    saved: clip.kind, text: row.optionalText(at: 0) ?? Self.text(of: forms), forms: forms,
                    source: clip.source, isSecret: clip.isSecret, digest: row.data(at: 1))
            }.first
        }
    }

    // MARK: Changing

    /// Moves `ids` to the front as used just now: the first of them is then the first of all.
    func touch(_ ids: [Int64]) throws {
        guard !ids.isEmpty else { return }
        try changing { database, _ in
            for id in ids.reversed() { try moveToFront(id, in: database) }
        }
    }

    private func moveToFront(_ id: Int64, in database: SQLiteDatabase) throws {
        try database.run(
            "UPDATE clips SET date = ?, position = (SELECT MAX(position) + 1 FROM clips) WHERE id = ?", now(), id)
    }

    /// Pins `ids` or lets them go.
    func setPinned(_ isPinned: Bool, _ ids: [Int64]) throws {
        guard !ids.isEmpty else { return }
        try changing { database, _ in
            for id in ids { try database.run("UPDATE clips SET isPinned = ? WHERE id = ?", isPinned, id) }
        }
    }

    /// Names `id`, or takes its name away with nil or a blank one.
    func rename(_ id: Int64, to name: String?) throws {
        let name = name?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        try changing { database, edit in
            try database.run("UPDATE clips SET name = ? WHERE id = ?", name.isEmpty ? nil : name, id)
            try index(id, in: database, &edit)
        }
    }

    /// Makes `text` the whole content of `id`, without styles, and finds its kind again. It stays where it is, and
    /// hidden if it was. Another item with this text goes, and leaves it the name, pin and collection it lacks.
    func replaceText(_ id: Int64, with text: String) throws -> Clip {
        try changing { database, edit in
            let old = try existing(id, in: database)
            let (kind, main) = ClipKind.find(in: text)
            let copied = Copied(kind: kind, text: main, forms: [ClipForm(plainText: text)], source: old.source)
            let twins = try database.rows(
                "SELECT id FROM clips WHERE digest = ? AND id != ?", copied.digest, id
            ) { $0.int64(at: 0) }
            for twin in twins {
                let other = try existing(twin, in: database)
                try remove([twin], in: database, &edit)
                try database.run(
                    "UPDATE clips SET name = ?, isPinned = ?, collection = ? WHERE id = ?", old.name ?? other.name,
                    old.isPinned || other.isPinned, old.collectionID ?? other.collectionID, id)
            }
            let digest = try database.rows("SELECT digest FROM clips WHERE id = ?", id) { $0.data(at: 0) }.first
            if digest != copied.digest {
                // They are of what it was before.
                try database.run("UPDATE clips SET imageText = NULL WHERE id = ?", id)
                try removePreview(of: id, in: database, &edit)
            }
            try setContent(copied, of: id, in: database, &edit)
            try index(id, text: main, in: database, &edit)
            return try existing(id, in: database)
        }
    }

    /// Shows `id` from now on, also when it is copied again, and lets the search find it.
    func stopHiding(_ id: Int64) throws {
        try changing { database, edit in
            try database.run("UPDATE clips SET isSecret = 0, staysShown = 1 WHERE id = ?", id)
            try index(id, in: database, &edit)
        }
    }

    /// Deletes `ids` with all that belongs to them.
    func delete(_ ids: [Int64]) throws {
        guard !ids.isEmpty else { return }
        try changing { try remove(ids, in: $0, &$1) }
    }
}
