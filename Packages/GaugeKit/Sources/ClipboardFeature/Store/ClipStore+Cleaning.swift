import Foundation
import SQLiteKit

/// Deleting: what the user clears, what is old or too much, and what nobody refers to.
extension ClipStore {
    /// What is neither pinned nor in a collection. Only this is deleted without being named.
    private static let isLoose = "NOT isPinned AND collection IS NULL"  // not a text: SQL

    /// How long cleaning waits before it rewrites the file once more. It is called after each copy too, and a long
    /// history takes a while. A little less than the hour between two cleanings, as no timer is exact.
    private static let rewriteInterval: TimeInterval = 3_000
    /// The most bytes of a database that are rewritten in memory.
    private static let rewrittenInMemory: Int64 = 100_000_000

    /// Deletes all but what is pinned or in a collection, and the history of a newer Gauge that was moved aside.
    /// Then the file is rewritten, so nothing of it is left there.
    func clear() throws {
        try changing { database, edit in
            let ids = try database.rows("SELECT id FROM clips WHERE \(Self.isLoose)") { $0.int64(at: 0) }
            try remove(ids, in: database, &edit)
        }
        files.removeUnsupported()
        rewrite()
    }

    /// Deletes what is older than `keepsFor` seconds, if given, then the oldest until the rest takes `limit` bytes
    /// at most, its previews and what the search needs included. Pinned items and those in a collection stay and
    /// don't count. Files that belong to no item go too, and about once an hour what was deleted goes from the file.
    func clean(keepsFor: TimeInterval?, limit: Int) throws {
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
        if lastRewrite.map({ abs(now().timeIntervalSince($0)) >= Self.rewriteInterval }) ?? true { rewrite() }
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

    /// Writes the search's index and the file anew if something was deleted since the last time. Until then pieces of
    /// it are in the index, and SQLite can leave a copy where it moved a row from; after this there are none. It also
    /// gives back the room.
    ///
    /// That it is to be done is in the file, so a crash doesn't lose it. When it fails, as on a full disk, nothing is
    /// harmed and a later cleaning tries again.
    private func rewrite() {
        do {
            guard try reading({ try $0.scalarInteger(ClipSchema.owesRewrite) }) != nil else { return }
            lastRewrite = now()
            try reading { database in
                try database.execute(ClipSchema.optimizeIndex)
                let size =
                    try (database.scalarInteger("PRAGMA page_count") ?? 0)
                    * (database.scalarInteger("PRAGMA page_size") ?? 0)
                // SQLite makes a second copy. A large one is a file in the user's temporary folder that has no name.
                if size > Self.rewrittenInMemory { try database.execute("PRAGMA temp_store = FILE") }
                defer { try? database.execute("PRAGMA temp_store = MEMORY") }
                try database.execute("VACUUM")
            }
            // The old pages are in the file until the log is written to it.
            emptyLog()
            if isLogEmpty { try reading { try $0.execute(ClipSchema.rewritten) } }
        } catch {
            ClipFiles.logger.error("Couldn't rewrite the history: \(String(describing: error), privacy: .public)")
            // It has what was written until then, which can be as large as the file.
            emptyLog()
        }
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
