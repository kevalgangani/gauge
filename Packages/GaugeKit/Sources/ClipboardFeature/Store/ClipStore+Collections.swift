import Foundation
import SQLiteKit

/// The collections, and which items are in them.
extension ClipStore {
    /// The collections, the oldest first.
    func collections() throws -> [ClipCollection] {
        try reading(collections(in:))
    }

    private func collections(in database: SQLiteDatabase) throws -> [ClipCollection] {
        try database.rows("SELECT id, name, color FROM collections ORDER BY id") {
            ClipCollection(
                id: $0.int64(at: 0), name: $0.text(at: 1),
                color: CollectionColor(rawValue: $0.text(at: 2)) ?? .blue)
        }
    }

    /// Makes a collection with `ids` in it, or neither. Throws a ``CollectionNameError`` when it can't have this name.
    func addCollection(_ name: String, _ color: CollectionColor, with ids: [Int64] = []) throws -> ClipCollection {
        try changing { database, _ in
            let name = try freeName(name, for: nil, in: database)
            try database.run("INSERT INTO collections(name, color) VALUES (?, ?)", name, color.rawValue)
            let id = try database.scalarInteger("SELECT last_insert_rowid()") ?? 0
            for clip in ids { try database.run("UPDATE clips SET collection = ? WHERE id = ?", id, clip) }
            return ClipCollection(id: id, name: name, color: color)
        }
    }

    /// Changes the name and color of `id`, which must be there. Throws a ``CollectionNameError`` when it can't have
    /// this name.
    func renameCollection(_ id: Int64, to name: String, _ color: CollectionColor) throws {
        try changing { database, edit in
            guard try collections(in: database).contains(where: { $0.id == id }) else { throw ClipStoreError.notFound }
            let name = try freeName(name, for: id, in: database)
            edit.erases = true
            try database.run("UPDATE collections SET name = ?, color = ? WHERE id = ?", name, color.rawValue, id)
        }
    }

    /// `name` without the space around it, if no collection but `id` has it in any case.
    private func freeName(_ name: String, for id: Int64?, in database: SQLiteDatabase) throws -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw CollectionNameError.empty }
        let others = try collections(in: database).filter { $0.id != id }
        guard !others.contains(where: { Self.folded($0.name) == Self.folded(name) }) else {
            throw CollectionNameError.taken
        }
        return name
    }

    /// Deletes the collection `id`. Its items stay in the history, and age like others from then on.
    func deleteCollection(_ id: Int64) throws {
        try changing { database, edit in
            edit.erases = true
            try database.run("DELETE FROM collections WHERE id = ?", id)
        }
    }

    /// Puts `ids` into a collection, out of the one they were in; nil puts them in none.
    func move(_ ids: [Int64], toCollection collection: Int64?) throws {
        guard !ids.isEmpty else { return }
        try changing { database, _ in
            for id in ids { try database.run("UPDATE clips SET collection = ? WHERE id = ?", collection, id) }
        }
    }
}
