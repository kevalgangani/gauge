import Foundation
import SQLiteKit
import os

/// The clipboard history on this Mac: what was copied, the collections, and the previews of links.
///
/// Everything a call changes is in one transaction, so a call that throws has changed nothing. Files are written
/// before the row that names them and deleted after it, so a crash leaves at most files that nobody refers to, and
/// ``clean(keepsFor:limit:mayRewrite:)`` deletes those.
actor ClipStore {
    /// The database's file name inside the store's folder.
    static let fileName = "Clipboard.sqlite"
    /// The folder inside it where the history of a newer Gauge is moved, so an upgrade can find it again.
    static let unsupportedFolderName = "Clipboard.unsupported"
    /// The most bytes of a form that are in the database; more go to a file.
    static let blobLimit = 65_536

    /// Something that is done at a certain moment. On its own in a lock, a closure would be wrapped once more each time
    /// it is taken out, until the stack is full.
    struct Hook: Sendable {
        var run: @Sendable () -> Void = {}
    }

    /// Gets how a clearing that came late went: nil when it was carried out. In a type of its own like ``Hook``.
    struct LateClearingHook: Sendable {
        var run: @Sendable (ClearingFailure?) -> Void = { _ in }
    }

    /// What a change leaves to do when it is saved or given up.
    struct Edit {
        /// The files it wrote, which go again if it fails.
        var written: [ClipFiles.File] = []
        /// The files nobody refers to once it is saved.
        var obsolete: [ClipFiles.File] = []
        /// Whether something that was copied or typed was deleted or replaced, and is to go from the files too.
        var erases = false
        /// The items of which only the preview changed, when nothing else did.
        var onlyPreviews: Set<Int64>?
    }

    let files: ClipFiles
    let now: @Sendable () -> Date
    let freeSpace: @Sendable (URL) -> Int64?
    /// Stops a rewrite of the file, and nothing else.
    let interrupter = SQLiteInterrupter()
    private var database: SQLiteDatabase?
    private(set) var wasOpened = false
    /// Whether nothing that was deleted is in SQLite's log of changes, and all that was deleted is so on the disk.
    private(set) var isLogEmpty = false
    /// When the file was last rewritten, or that was tried.
    var lastRewrite: Date?
    /// Whether that failed, so it isn't tried again before its time.
    var hasRewriteFailed = false
    /// Whether the last cleaning that may rewrite the file left that undone for more than a day.
    var isRewriteLate = false
    /// See ``clearingCount``.
    let clearings = OSAllocatedUnfairLock(initialState: 0)
    /// The number of the last of them that worked.
    var lastCleared = 0
    /// Since when a clearing is owed, as the file says. Anyone can ask, also while the store is busy.
    let clearingSince = OSAllocatedUnfairLock<Date?>(initialState: nil)
    /// The clearing that the note asks for and that isn't carried out. The next change does it first or gives it up, so
    /// it can't reach what came or was let go of since.
    var pendingClearing: ClipFiles.Clearing?
    /// Whether that is being done.
    var isCarryingOut = false
    /// Why the last try failed where nobody waited for it; nil when it didn't, or when another connection was in the
    /// way.
    var lateFailure: ClearingFailure?
    /// The number of a clearing that the user was told had failed, until the database has it. It and those before
    /// aren't to be carried out any more.
    var refusedClearing: Int64?
    /// Happens when a clearing that came late was carried out, or is given up, so the user can be told.
    let onLateClearing = OSAllocatedUnfairLock(initialState: LateClearingHook())
    private let announcer = ClipAnnouncer()

    /// A store in `directory`, which is its own: others mustn't put anything there. Nothing is read or written
    /// until ``open()``.
    ///
    /// `freeSpace`: the bytes that are free where a folder is; nil when that isn't known.
    init(
        directory: URL, now: @escaping @Sendable () -> Date = { Date() },
        freeSpace: @escaping @Sendable (URL) -> Int64? = ClipFiles.freeSpace(at:)
    ) {
        files = ClipFiles(directory: directory)
        self.now = now
        self.freeSpace = freeSpace
    }

    /// Opens the history or makes an empty one. One from a newer Gauge is moved aside. Of a damaged one all is kept but
    /// the search's index, which is made anew; if more than that is damaged, it is replaced.
    func open() throws {
        guard database == nil else { return }
        try ClipStoreError.translating { database = try openDatabase() }
        wasOpened = true
        // After a crash, what was deleted may still be in the log.
        emptyLog()
        loadClearing()
        resumeClearing()
    }

    /// Whether the history's file is open.
    var isOpen: Bool { database != nil }

    /// Closes the history's file. Whatever needs it opens it again.
    func close() {
        database?.close()
        database = nil
    }

    /// Says when something in the history changed, and what. Changes that come while nobody looks are one.
    nonisolated func changes() -> AsyncStream<ClipChange> { announcer.changes() }

    /// Where the picture or icon `name` of a ``LinkPreview`` is.
    nonisolated func previewFile(_ name: String) -> URL {
        files.url(of: ClipFiles.File(folder: .previews, name: name))
    }

    // MARK: Working with the database

    /// Runs `body` on the open database. When SQLite finds only the search's index damaged, that is made anew and
    /// `body` runs once more. When more is damaged, an empty database takes its place and this throws.
    func reading<T>(_ body: (SQLiteDatabase) throws -> T) throws -> T {
        guard wasOpened else { throw ClipStoreError.notOpen }
        // It was closed, or it was damaged and couldn't be replaced; then this tries again until it works.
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
            self.database = database
            return isWhole
        } catch {
            ClipFiles.logger.error("Couldn't recover the history: \(String(describing: error), privacy: .public)")
            return false
        }
    }

    /// Runs `body` in a transaction, and says that something changed. A clearing that is still to be carried out comes
    /// first, or is given up.
    func changing<T>(_ body: (SQLiteDatabase, inout Edit) throws -> T) throws -> T {
        try settlePending()
        var edit = Edit()
        do {
            let result = try reading { database in
                // This is the second time if the index was damaged.
                files.remove(edit.written)
                edit = Edit()
                return try database.transaction {
                    if let refusedClearing { try ClipSchema.settleClearing(refusedClearing, in: database) }
                    let result = try body(database, &edit)
                    if edit.erases { try ClipSchema.oweRewrite(since: now(), in: database) }
                    return result
                }
            }
            refusedClearing = nil
            if edit.erases { emptyLog() }
            // Until then the deletion may not be on the disk, and a power loss would bring back a row without its
            // file. If that failed, cleaning deletes them.
            if isLogEmpty { files.remove(edit.obsolete) }
            announcer.announce(edit.onlyPreviews.map { .previews($0) } ?? .any)
            return result
        } catch {
            files.remove(edit.written)
            // What was written until then can be as large as the file, and is missing for the next change.
            if (error as? ClipStoreError)?.mayLackRoom == true { emptyLog() }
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
    /// `size` is the one that a picture is shown in, if it is known: finding it out isn't for the store, which does one
    /// thing after the other.
    func save(_ copied: Copied, size: CGSize? = nil) throws -> Clip {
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
            try setContent(copied, size: size, of: id, in: database, &edit)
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
            if try existing(id, in: database).name != nil { edit.erases = true }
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

    /// Deletes `ids` with all that belongs to them, all or none.
    func delete(_ ids: [Int64]) throws {
        guard !ids.isEmpty else { return }
        try changing { database, edit in
            try checkRoom(toDelete: ids, in: database)
            try remove(ids, in: database, &edit)
        }
    }
}
