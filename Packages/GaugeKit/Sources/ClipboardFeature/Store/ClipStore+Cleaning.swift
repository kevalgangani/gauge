import Foundation
import SQLiteKit

/// Deleting: what the user clears, what is old or too much, and what nobody refers to.
extension ClipStore {
    /// What is neither pinned nor in a collection. Only this is deleted without being named.
    private static let isLoose = "NOT isPinned AND collection IS NULL"  // not a text: SQL

    /// Deletes all but what is pinned or in a collection.
    func clear() throws {
        try changing { database, edit in
            let ids = try database.rows("SELECT id FROM clips WHERE \(Self.isLoose)") { $0.int64(at: 0) }
            try remove(ids, in: database, &edit)
        }
    }

    /// Deletes what is older than `keepsFor` seconds, if given, then the oldest until the rest takes `limit` bytes
    /// at most, its previews included. Pinned items and those in a collection stay and don't count. Files that
    /// belong to no item go too.
    func clean(keepsFor: TimeInterval?, limit: Int) throws {
        // The clock may have been moved back: an item from the future isn't old.
        let oldest = keepsFor.map { now() - $0 } ?? .distantPast
        let ids = try reading { database in
            try database.rows(
                """
                SELECT id FROM (
                    SELECT id, date, SUM(clips.byteCount + COALESCE(previews.byteCount, 0))
                        OVER (ORDER BY position DESC) AS total
                    FROM clips LEFT JOIN previews ON clip = id WHERE \(Self.isLoose) AND date >= ?1)
                WHERE total > ?2
                UNION ALL SELECT id FROM clips WHERE \(Self.isLoose) AND date < ?1
                """, oldest, limit
            ) { $0.int64(at: 0) }
        }
        try delete(ids)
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
                try database.run("UPDATE clips SET imageText = NULL WHERE id = ?", id)
                try index(id, in: database, &edit)
            }
        }
    }

    /// Deletes `ids` from every table.
    func remove(_ ids: [Int64], in database: SQLiteDatabase, _ edit: inout Edit) throws {
        for id in ids {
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
