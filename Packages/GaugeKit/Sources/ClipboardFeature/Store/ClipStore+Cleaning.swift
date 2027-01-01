import Foundation
import SQLiteKit

/// Deleting: what the user clears, what is old or too much, and what nobody refers to.
extension ClipStore {
    /// What is neither pinned nor in a collection. Only this is deleted without being named.
    private static let isLoose = "NOT isPinned AND collection IS NULL"  // not a text: SQL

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

    /// Deletes all but what is pinned or in a collection, and the history of a newer Gauge that was moved aside.
    /// Then the file is rewritten, so nothing of it is left there. If that gives way, ``finishClearing(since:)`` and
    /// the next cleaning do it, however short ago the last one was. `request`: as for a cleaning.
    nonisolated(nonsending) func clear(since request: SQLiteInterrupter.Request? = nil) async throws {
        try await clearAll(since: request ?? interrupter.request())
    }

    private func clearAll(since request: SQLiteInterrupter.Request) throws {
        try interrupter.accepting(since: request) { try clearAll() }
    }

    private func clearAll() throws {
        try changing { database, edit in
            let ids = try database.rows("SELECT id FROM clips WHERE \(Self.isLoose)") { $0.int64(at: 0) }
            try remove(ids, in: database, &edit)
            // What was deleted before is cleared too.
            if try edit.erases || database.scalarInteger(ClipSchema.owesRewrite) != nil {
                try database.execute(ClipSchema.oweClearing)
            }
        }
        files.removeUnsupported()
        hasRewriteFailed = false
        rewrite()
    }

    /// Whether a ``clear()`` gave way before the file was rewritten. Not when that failed, as on a full disk: then it
    /// waits like any other.
    var isClearingOwed: Bool {
        guard !hasRewriteFailed else { return false }
        return (try? reading { try $0.scalarInteger(ClipSchema.owesClearing) }) != nil
    }

    /// Does what ``isClearingOwed`` says, if anything, and no other cleaning. `request`: as for a cleaning.
    nonisolated(nonsending) func finishClearing(since request: SQLiteInterrupter.Request? = nil) async throws {
        try await finish(since: request ?? interrupter.request())
    }

    private func finish(since request: SQLiteInterrupter.Request) throws {
        try Task.checkCancellation()
        interrupter.accepting(since: request) { if isClearingOwed { rewrite() } }
    }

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
        // The clock may have been moved back: an item from the future isn't old.
        let oldest = keepsFor.map { now() - $0 } ?? .distantPast
        let ids = try reading { database in
            try database.rows(
                """
                SELECT id FROM (
                    SELECT id, date, SUM(clips.byteCount + indexBytes + COALESCE(previews.byteCount, 0))
                        OVER (ORDER BY position DESC) AS total
                    FROM clips LEFT JOIN previews ON clip = id WHERE \(Self.isLoose) AND date >= ?1)
                WHERE total > ?2
                UNION ALL SELECT id FROM clips WHERE \(Self.isLoose) AND date < ?1
                """, oldest, limit
            ) { $0.int64(at: 0) }
        }
        try delete(ids)
        if !isLogEmpty { emptyLog() }
        if mayRewrite {
            let isTime = lastRewrite.map { abs(now().timeIntervalSince($0)) >= Self.rewriteInterval } ?? true
            if isTime || isClearingOwed { rewrite() }
            noticeLateRewrite()
        }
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
    private func rewrite() {
        let last = (lastRewrite, hasRewriteFailed)
        do {
            guard try reading({ try $0.scalarInteger(ClipSchema.owesRewrite) }) != nil, !interrupter.isStopped
            else { return }
            (lastRewrite, hasRewriteFailed) = (now(), true)
            let isDone = try reading(rewriteAll(in:))
            // The old pages are in the file until the log is written to it.
            emptyLog()
            guard isDone, isLogEmpty else { return }
            try reading { try $0.execute(ClipSchema.rewritten) }
            hasRewriteFailed = false
        } catch {
            if (error as? ClipStoreError)?.isInterruption == true {
                (lastRewrite, hasRewriteFailed) = last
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
        let needed = try Int64(Double(usedBytes(of: database)) * share) + Self.sparedBytes
        guard let free = freeSpace(files.directory), free < needed else { return }
        throw SQLiteError.full
    }

    /// Deletes every preview of a link, for when the user turns them off.
    func deletePreviews() throws {
        try changing { database, edit in
            for id in try database.rows("SELECT clip FROM previews", read: { $0.int64(at: 0) }) {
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
