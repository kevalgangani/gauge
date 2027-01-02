import Foundation
import SQLiteKit

/// Deleting: what is old or too much, and what nobody refers to.
extension ClipStore {
    /// What is neither pinned nor in a collection. Only this is deleted without being named.
    static let isLoose = "NOT isPinned AND collection IS NULL"  // not a text: SQL

    /// How long cleaning waits before it rewrites the file once more: a long history takes a while. A little less than
    /// the hour between two cleanings, as no timer is exact.
    private static let rewriteInterval: TimeInterval = 3_000
    /// How long a rewrite can be put off before that is worth a word in the log.
    private static let lateAfter: TimeInterval = 86_400
    /// The most bytes of a database that are rewritten in memory.
    private static let rewrittenInMemory: Int64 = 100_000_000

    /// The most room that the steps of a rewrite took in trials, as a share of what the file uses then, and a little
    /// more. Making the index anew logs each page that was or will be of it, once.
    private static let rebuildRoom = 1.2
    /// The whole file is in the log once.
    private static let rewriteRoom = 1.2
    /// The temporary copy is on the volume too.
    private static let largeRewriteRoom = 2.2
    /// What is left for everything else, in any case.
    private static let sparedBytes: Int64 = 20_000_000

    /// The most items that are deleted in one transaction when nobody named them, and about the most bytes they have
    /// in the database. Each page that is overwritten is in SQLite's log first, so a whole history at once would need
    /// its size once more.
    static let batch = (count: 200, bytes: Int64(2_000_000))
    /// What is reckoned for the log of a deletion besides twice the bytes of the items. Each item touches pages of its
    /// own, and at any deletion SQLite may put parts of the index together: the longer the history, the larger those
    /// are, and with many items it happens more often. So the most for that is `mostMerging` or this share of the file,
    /// but never more than `mostShare`, as clearing a long history is what makes room. Without ``sparedBytes`` on top
    /// that is `mostAlone`.
    ///
    /// The figures are from about 3,000 measured deletions in histories of up to 25,000 items and 300 MB, and a little
    /// more. They are no upper limits: SQLite promises none. The most that one item took was 4.6 MB, and 200 took 32
    /// when they were from all over the history, and 17 when they were the oldest.
    private static let roomAround = (
        item: Int64(32_000), merging: Int64(5_500_000), mostMerging: Int64(9_000_000), share: Int64(4),
        mostShare: Int64(15_000_000), mostAlone: Int64(25_000_000)
    )
    /// The log of a deletion never had more than 1.2 times what the file uses. So twice that and this is enough, and
    /// a short history can be cleared with little room.
    private static let roomBesideFile: Int64 = 300_000
    /// Up to this many bytes of items a deletion is small. It needs what it takes and spares nothing, as it may be
    /// what the user does because the disk is full. So does one that deletes larger files than that, as it makes room,
    /// and one of a single item, as it can't be done in smaller parts.
    private static let smallBytes: Int64 = 1_000_000

    /// Deletes what is older than `keepsFor` seconds, if given, then the oldest until the rest takes `limit` bytes
    /// at most, its previews and what the search needs included. Pinned items and those in a collection stay and
    /// don't count. Files that belong to no item go too, and about once an hour what was deleted goes from the file,
    /// or at once what ``clear(since:)`` left.
    ///
    /// `mayRewrite`: whether the last of these is done. Not after a copy: one that gave way to something would begin
    /// again at each. `request`: when it was asked for, if that was before this call. When its task was cancelled
    /// before its turn came, it throws a `CancellationError` and does nothing.
    nonisolated(nonsending) func clean(
        keepsFor: TimeInterval?, limit: Int, mayRewrite: Bool = true, since request: SQLiteInterrupter.Request? = nil
    ) async throws {
        try await cleanAll(
            keepsFor: keepsFor, limit: limit, mayRewrite: mayRewrite, since: request ?? interrupter.request())
    }

    private func cleanAll(
        keepsFor: TimeInterval?, limit: Int, mayRewrite: Bool, since request: SQLiteInterrupter.Request
    ) throws {
        try Task.checkCancellation()
        try interrupter.accepting(since: request) {
            try cleanAll(keepsFor: keepsFor, limit: limit, mayRewrite: mayRewrite)
        }
    }

    private func cleanAll(keepsFor: TimeInterval?, limit: Int, mayRewrite: Bool) throws {
        var ids = try unwanted(keepsFor: keepsFor, limit: limit, where: Self.isLoose)[...]
        while !ids.isEmpty {
            ids = try changing { database, edit in
                let part = try firstBatch(of: ids, in: database)
                try checkRoom(toDelete: part, in: database)
                try remove(part, in: database, &edit)
                return ids.dropFirst(part.count)
            }
        }
        if !isLogEmpty { emptyLog() }
        if mayRewrite {
            resumeClearing()
            if isRewriteDue || isClearingOwed { rewrite() }
            noticeLateRewrite()
        }
        try removeLostFiles()
    }

    /// The items that are too old or too much, the oldest first. `isLoose`: which are looked at, in SQL.
    func unwanted(keepsFor: TimeInterval?, limit: Int, where isLoose: String) throws -> [Int64] {
        // The clock may have been moved back: an item from the future isn't old.
        let oldest = keepsFor.map { now() - $0 } ?? .distantPast
        return try reading { database in
            try database.rows(
                """
                SELECT id, position FROM (
                    SELECT id, position, SUM(clips.byteCount + indexBytes + COALESCE(previews.byteCount, 0))
                        OVER (ORDER BY position DESC) AS total
                    FROM clips LEFT JOIN previews ON clip = id WHERE \(isLoose) AND date >= ?1)
                WHERE total > ?2
                UNION ALL SELECT id, position FROM clips WHERE \(isLoose) AND date < ?1
                ORDER BY position
                """, oldest, limit
            ) { $0.int64(at: 0) }
        }
    }

    /// Whether the last rewrite is long enough ago for another.
    var isRewriteDue: Bool { lastRewrite.map { abs(now().timeIntervalSince($0)) >= Self.rewriteInterval } ?? true }

    /// Deletes the files that belong to no item.
    func removeLostFiles() throws {
        // A power loss could still bring back what refers to them.
        guard isLogEmpty else { return }
        let used = try reading { database in
            let blobs = try database.rows("SELECT file FROM forms WHERE file IS NOT NULL") {
                ClipFiles.File(folder: .blobs, name: $0.text(at: 0))
            }
            let previews = try database.rows("SELECT imageFile, iconFile FROM previews") { row in
                [row.optionalText(at: 0), row.optionalText(at: 1)].compactMap(\.self)
                    .map { ClipFiles.File(folder: .previews, name: $0) }
            }
            return Set(blobs).union(previews.joined())
        }
        try ClipStoreError.translating { try files.removeAll(except: used) }
    }

    /// Stops a rewrite of the file that runs, or that is to come in something that was asked for, so the store can
    /// answer. Nothing else stops. A cleaning asked for later that may rewrite does it, if it is time for one or this
    /// stopped a clearing. Returns at once. See ``Recorder/giveWay()``.
    nonisolated func interruptCleaning() { interrupter.interrupt() }

    /// Writes the search's index and the file anew if something was deleted since the last time. Until then pieces of
    /// it are in the index, and SQLite can leave a copy where it moved a row from; after this there are none. It also
    /// gives back the room.
    ///
    /// That it is to be done is in the file, so a crash doesn't lose it. When it fails, as on a full disk, nothing is
    /// harmed and a cleaning an hour later tries again.
    func rewrite() {
        let last = lastRewrite
        do {
            guard try reading({ try $0.scalarInteger(ClipSchema.owesRewrite) }) != nil else { return }
            // Gauge may have ended between the two parts of a clearing.
            if try reading({ try $0.scalarInteger(ClipSchema.owesClearing) }) != nil { files.removeUnsupported() }
            guard !interrupter.isStopped else {
                hasRewriteFailed = false
                return
            }
            (lastRewrite, hasRewriteFailed) = (now(), true)
            let isDone = try reading(rewriteAll(in:))
            // The old pages are in the file until the log is written to it.
            emptyLog()
            guard isDone, isLogEmpty else { return }
            try reading { try $0.execute(ClipSchema.rewritten) }
            hasRewriteFailed = false
            settleNote()
        } catch {
            if (error as? ClipStoreError)?.isInterruption == true {
                (lastRewrite, hasRewriteFailed) = (last, false)
            } else {
                ClipFiles.logger.error("Couldn't rewrite the history: \(String(describing: error), privacy: .public)")
            }
            // It has what was written until then, which can be as large as the file.
            emptyLog()
        }
    }

    /// Says in the log when what was deleted more than a day ago may still be in the file.
    private func noticeLateRewrite() {
        guard let since = try? reading({ try $0.scalarInteger(ClipSchema.owedSince) }) else {
            isRewriteLate = false
            return
        }
        let time = now().timeIntervalSinceReferenceDate - Double(since)
        isRewriteLate = time > Self.lateAfter
        guard isRewriteLate else { return }
        ClipFiles.logger.notice("The history is to be rewritten for \(Int(time / 3_600), privacy: .public) hours now")
    }

    /// Does the long part of ``rewrite()``, which ``interruptCleaning()`` can stop. False when another connection is
    /// in the way.
    private func rewriteAll(in database: SQLiteDatabase) throws -> Bool {
        try checkRoom(for: Self.rebuildRoom, in: database)
        let isLogEmpty = try database.interruptible(by: interrupter) {
            try database.execute(ClipSchema.rebuildIndex)
            return try ClipSchema.emptyLog(of: database)
        }
        guard isLogEmpty else { return false }
        // Only now it is known what is left. SQLite makes a second copy of it, a large one as a file in the user's
        // temporary folder that has no name.
        let isLarge = try usedBytes(of: database) > Self.rewrittenInMemory
        try checkRoom(for: isLarge ? Self.largeRewriteRoom : Self.rewriteRoom, in: database)
        if isLarge { try database.execute("PRAGMA temp_store = FILE") }
        defer { if isLarge { try? database.execute("PRAGMA temp_store = MEMORY") } }
        try database.interruptible(by: interrupter) { try database.execute("VACUUM") }
        return true
    }

    /// The bytes of the file that are in use. What is empty isn't written anew.
    private func usedBytes(of database: SQLiteDatabase) throws -> Int64 {
        func value(_ name: String) throws -> Int64 { try database.scalarInteger("PRAGMA \(name)") ?? 0 }
        return try (value("page_count") - value("freelist_count")) * value("page_size")
    }

    /// Throws unless `share` times what the file uses is free, and some more. A full volume would keep SQLite from
    /// writing its log to the file, and then nothing could be saved or deleted any more.
    private func checkRoom(for share: Double, in database: SQLiteDatabase) throws {
        try checkRoom(Int64(Double(usedBytes(of: database)) * share) + Self.sparedBytes)
    }

    private func checkRoom(_ needed: Int64) throws {
        guard let free = freeSpace(files.directory), free < needed else { return }
        throw SQLiteError.full
    }

    // MARK: Parts

    /// As many of `ids`, from the first on, as are deleted together. A large one is on its own.
    func firstBatch(of ids: ArraySlice<Int64>, in database: SQLiteDatabase) throws -> [Int64] {
        var (part, bytes) = ([Int64](), Int64(0))
        for id in ids.prefix(Self.batch.count) {
            bytes += try size(of: id, in: database).stored
            guard part.isEmpty || bytes <= Self.batch.bytes else { break }
            part.append(id)
        }
        return part
    }

    /// The same as for a rewrite, before `ids` are deleted.
    func checkRoom(toDelete ids: [Int64], in database: SQLiteDatabase) throws {
        try checkRoom(room(toDelete: ids, in: database))
    }

    /// The bytes that are to be free before `ids` are deleted.
    func room(toDelete ids: [Int64], in database: SQLiteDatabase) throws -> Int64 {
        let sizes = try ids.map { try size(of: $0, in: database) }
        let (stored, count, used) = (sizes.reduce(0) { $0 + $1.stored }, Int64(ids.count), try usedBytes(of: database))
        let around = Self.roomAround
        func taken(atMost most: Int64) -> Int64 {
            let merging = min(count * around.merging, max(around.mostMerging, min(used / around.share, most)))
            return min(2 * stored + min(count * around.item + merging, 2 * used), 2 * used + Self.roomBesideFile)
        }
        let alone = taken(atMost: around.mostAlone)
        let isSmall = stored <= Self.smallBytes && ids.count < Self.batch.count
        let makesRoom = sizes.reduce(0) { $0 + $1.inFiles } > alone
        return isSmall || makesRoom || ids.count == 1 ? alone : taken(atMost: around.mostShare) + Self.sparedBytes
    }

    /// The bytes of `id` that are in the database, and those in files of its own.
    private func size(of id: Int64, in database: SQLiteDatabase) throws -> (stored: Int64, inFiles: Int64) {
        let sizes = try database.rows(
            """
            SELECT indexBytes, byteCount, COALESCE((SELECT SUM(LENGTH(data)) FROM forms WHERE clip = clips.id), 0),
                COALESCE((SELECT byteCount FROM previews WHERE clip = clips.id), 0)
            FROM clips WHERE id = ?
            """, id
        ) { row in
            let inDatabase = row.int64(at: 2)
            return (row.int64(at: 0) + inDatabase, row.int64(at: 1) - inDatabase + row.int64(at: 3))
        }
        return sizes.first ?? (0, 0)
    }

    /// Deletes every preview of a link, for when the user turns them off.
    func deletePreviews() throws {
        try changing { database, edit in
            let ids = try database.rows("SELECT clip FROM previews") { $0.int64(at: 0) }
            edit.onlyPreviews = Set(ids)
            for id in ids {
                try removePreview(of: id, in: database, &edit)
                try index(id, in: database, &edit)
            }
        }
    }

    /// Deletes every text found in a picture, for when the user turns that off.
    func deleteImageTexts() throws {
        try changing { database, edit in
            let ids = try database.rows("SELECT id FROM clips WHERE imageText IS NOT NULL") { $0.int64(at: 0) }
            for id in ids {
                edit.erases = true
                try database.run("UPDATE clips SET imageText = NULL WHERE id = ?", id)
                try index(id, in: database, &edit)
            }
        }
    }

    /// Deletes `ids` from every table.
    func remove(_ ids: [Int64], in database: SQLiteDatabase, _ edit: inout Edit) throws {
        for id in ids {
            edit.erases = true
            edit.obsolete += try database.rows("SELECT file FROM forms WHERE clip = ? AND file IS NOT NULL", id) {
                ClipFiles.File(folder: .blobs, name: $0.text(at: 0))
            }
            try removePreview(of: id, in: database, &edit)
            try unindex(id, in: database, &edit)
            // Its forms go with it.
            try database.run("DELETE FROM clips WHERE id = ?", id)
        }
    }
}
