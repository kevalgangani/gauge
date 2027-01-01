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
    /// The folder inside it where the history of a newer Gauge is moved, so an upgrade can find it again.
    static let unsupportedFolderName = "Clipboard.unsupported"
    /// The most bytes of a form that are in the database; more go to a file.
    static let blobLimit = 65_536

    /// What a change leaves to do when it is saved or given up.
    struct Edit {
        /// The files it wrote, which go again if it fails.
        var written: [ClipFiles.File] = []
        /// The files nobody refers to once it is saved.
        var obsolete: [ClipFiles.File] = []
        /// Whether something that was copied or typed was deleted or replaced, and is to go from the files too.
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
    private let mayEraseIndex: Bool
    /// Whether nothing that was deleted is in SQLite's log of changes, and all that was deleted is so on the disk.
    private(set) var isLogEmpty = false
    /// When ``rewrite()`` last ran.
    var lastRewrite: Date?
    private let announcer = ClipAnnouncer()

    /// A store in `directory`, which is its own: others mustn't put anything there. Nothing is read or written
    /// until ``open()``. With `erasesIndex` false it does as where SQLite can't erase a text from the search's index.
    init(directory: URL, erasesIndex: Bool = true, now: @escaping @Sendable () -> Date = { Date() }) {
        mayEraseIndex = erasesIndex
        files = ClipFiles(directory: directory)
        self.now = now
    }

    /// Opens the history or makes an empty one. One from a newer Gauge is moved aside. Of a damaged one all is kept but
    /// the search's index, which is made anew; if more than that is damaged, it is replaced.
    func open() throws {
        guard database == nil else { return }
        try ClipStoreError.translating { use(try openDatabase()) }
        wasOpened = true
        // After a crash, what was deleted may still be in the log.
        emptyLog()
    }

    private func use(_ database: SQLiteDatabase) {
        self.database = database
        eraseFromIndex(in: database)
    }

    /// Has SQLite erase a deleted text from the search's index, if it can.
    private func eraseFromIndex(in database: SQLiteDatabase) {
        erasesIndex = mayEraseIndex && ClipSchema.erasesIndex(of: database)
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

    /// Runs `body` on the open database. When SQLite finds only the search's index damaged, that is made anew and
    /// `body` runs once more. When more is damaged, an empty database takes its place and this throws.
    func reading<T>(_ body: (SQLiteDatabase) throws -> T) throws -> T {
        guard wasOpened else { throw ClipStoreError.notOpen }
        // It was damaged and couldn't be replaced; try again until it works.
        if database == nil { try open() }
        guard let database else { throw ClipStoreError.notOpen }
        do {
            return try ClipStoreError.translating { try body(database) }
        } catch let error as ClipStoreError where error.isCorruption {
            guard recover(), let database = self.database else { throw error }
            return try ClipStoreError.translating { try body(database) }
        }
    }

    /// Puts the damaged database right. True when nothing was lost.
    private func recover() -> Bool {
        database?.close()
        database = nil
        defer { announcer.announce() }
        do {
            let (database, isWhole) = try ClipStoreError.translating { try recoveredDatabase() }
            use(database)
            return isWhole
        } catch {
            ClipFiles.logger.error("Couldn't recover the history: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    /// Runs `body` in a transaction, and says that something changed.
    func changing<T>(_ body: (SQLiteDatabase, inout Edit) throws -> T) throws -> T {
        var edit = Edit()
        let erasedIndex = erasesIndex
        // Also when the change failed: what SQLite goes by then may not be what the file says.
        defer { if erasedIndex, !erasesIndex, let database { eraseFromIndex(in: database) } }
        do {
            let result = try reading { database in
                // This is the second time if the index was damaged.
                files.remove(edit.written)
                edit = Edit()
                return try database.transaction {
                    let result = try body(database, &edit)
                    if edit.unindexed > 0, !erasesIndex { try database.execute(ClipSchema.optimizeIndex) }
                    if edit.erases { try database.execute(ClipSchema.oweRewrite) }
                    return result
                }
            }
            if edit.erases { emptyLog() }
            // Until then the deletion may not be on the disk, and a power loss would bring back a row without its
            // file. If that failed, cleaning deletes them.
            if isLogEmpty { files.remove(edit.obsolete) }
            announcer.announce()
            return result
        } catch {
            files.remove(edit.written)
            throw error
        }
    }

    /// Empties SQLite's log of changes, where what was deleted stays until it is overwritten. When that fails,
    /// ``isLogEmpty`` says so and the next cleaning tries again.
    func emptyLog() {
        do {
            isLogEmpty = try reading(ClipSchema.emptyLog(of:))
            if !isLogEmpty { ClipFiles.logger.notice("The log is in use and couldn't be emptied") }
        } catch {
            isLogEmpty = false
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
            try index(id, in: database, &edit)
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
            if try clip(id, in: database)?.name != nil { edit.erases = true }
            try database.run("UPDATE clips SET name = ? WHERE id = ?", name.isEmpty ? nil : name, id)
            try index(id, in: database, &edit)
        }
    }

    /// Makes `text` the whole content of `id`, without styles, and finds its kind again. It stays where it is, and
    /// hidden if it was. Another item with this text goes, and leaves it the name, pin and collection it lacks. If
    /// that one was hidden, this one is too, unless the user said that it isn't to be.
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
                    """
                    UPDATE clips SET name = ?, isPinned = ?, collection = ?,
                        isSecret = isSecret OR (? AND NOT staysShown) WHERE id = ?
                    """, old.name ?? other.name, old.isPinned || other.isPinned,
                    old.collectionID ?? other.collectionID, other.isSecret, id)
            }
            let digest = try database.rows("SELECT digest FROM clips WHERE id = ?", id) { $0.data(at: 0) }.first
            if digest != copied.digest {
                // They are of what it was before.
                try database.run("UPDATE clips SET imageText = NULL WHERE id = ?", id)
                try removePreview(of: id, in: database, &edit)
            }
            try setContent(copied, of: id, in: database, &edit)
            try index(id, in: database, &edit)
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
