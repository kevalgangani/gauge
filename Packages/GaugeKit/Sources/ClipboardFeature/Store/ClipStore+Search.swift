import Foundation
import SQLiteKit

/// Listing and searching.
extension ClipStore {
    /// How much of a query is used, in Unicode scalars and in words. SQLite refuses a very long one.
    private static let queryLimit = (scalars: 1_000, words: 50)

    /// The items of `filter` and `kind`, the newest first. With words in `matching`, those that have every one of
    /// them in the text, name, app, title, site or image text. A hidden item is listed and never found.
    func clips(_ filter: ClipFilter, kind: ClipKind?, matching: String, offset: Int, limit: Int) throws -> [Clip] {
        let (condition, values) = Self.condition(filter, kind: kind, matching: matching)
        return try reading { database in
            try database.rows(
                // not a text: SQL
                "\(Self.selectClips) WHERE \(condition) ORDER BY position DESC LIMIT ? OFFSET ?",
                values: values + [limit, offset], read: Self.clip(from:))
        }
    }

    /// How many items ``clips(_:kind:matching:offset:limit:)`` can list.
    func count(_ filter: ClipFilter, kind: ClipKind?, matching: String) throws -> Int {
        let (condition, values) = Self.condition(filter, kind: kind, matching: matching)
        return try reading { database in
            try database.rows("SELECT COUNT(*) FROM clips WHERE \(condition)", values: values) {
                Int($0.int64(at: 0))
            }.first ?? 0
        }
    }

    private static func condition(
        _ filter: ClipFilter, kind: ClipKind?, matching: String
    ) -> (sql: String, values: [(any SQLiteValue)?]) {
        var conditions: [String] = []
        var values: [(any SQLiteValue)?] = []
        switch filter {
        case .all: conditions.append("TRUE")
        case .pinned: conditions.append("isPinned")
        case .collection(let id):
            // not a text: SQL
            conditions.append("collection = ?")
            values.append(id)
        }
        if let kind {
            // not a text: SQL
            conditions.append("kind = ?")
            values.append(kind.rawValue)
        }
        let words = words(of: matching)
        if !words.isEmpty {
            let (found, patterns) = search(words)
            // not a text: SQL
            conditions.append("clips.id IN (SELECT rowid FROM search WHERE \(found))")
            values += patterns as [any SQLiteValue]
        }
        return (conditions.joined(separator: " AND "), values)
    }

    private static func words(of query: String) -> [String] {
        folded(String(String.UnicodeScalarView(query.unicodeScalars.prefix(queryLimit.scalars))))
            .unicodeScalars.split { $0.properties.isWhitespace }.prefix(queryLimit.words).map { String($0) }
    }

    /// Finds `words` in the index, which has pieces of three, or by reading every text when one is shorter. The
    /// index counts Unicode scalars, not characters.
    private static func search(_ words: [String]) -> (sql: String, values: [String]) {
        if words.allSatisfy({ $0.unicodeScalars.count >= 3 }) {
            let quoted = words.map { "\"" + $0.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
            // not a text: SQL
            return ("search MATCH ?", [quoted.joined(separator: " AND ")])
        }
        let patterns = words.map { word in
            "%" + word.replacing(/[%_\\]/) { "\\" + $0.output } + "%"
        }
        // not a text: SQL
        return (patterns.map { _ in #"content LIKE ? ESCAPE '\'"# }.joined(separator: " AND "), patterns)
    }

    /// `text` in small letters and with each accent written one way, so the same text is found in any case. SQLite
    /// does this for the index, but for `LIKE` only with the letters A to Z. It also ends a text at a zero.
    static func folded(_ text: String) -> String {
        text.lowercased().precomposedStringWithCanonicalMapping.replacingOccurrences(of: "\0", with: "\n")
    }

    // MARK: The index

    /// How many texts are erased from the index one by one. From about here on, writing it anew is faster.
    private static let erasedOneByOne = 30

    /// Brings what the search knows of `id` up to date: nothing when it is hidden. `text` is its whole text, if it
    /// is at hand.
    func index(_ id: Int64, text: String? = nil, in database: SQLiteDatabase, _ edit: inout Edit) throws {
        guard let clip = try clip(id, in: database) else { return }
        let old = try database.rows("SELECT content FROM search WHERE rowid = ?", id) { $0.text(at: 0) }.first
        var new: String?
        if !clip.isSecret {
            let whole = try text ?? wholeText(of: id, in: database) ?? clip.excerpt
            let parts = [
                clip.name, clip.source.name, clip.preview?.title, clip.preview?.site, clip.imageText, whole,
            ]
            // No word of a query has a new line in it, so none is found across two of them.
            new = Self.folded(parts.compactMap(\.self).joined(separator: "\n"))
        }
        guard old != new else { return }
        try unindex(id, in: database, &edit)
        if let new { try database.run("INSERT INTO search(rowid, content) VALUES (?, ?)", id, new) }
    }

    /// Takes `id` out of the search.
    func unindex(_ id: Int64, in database: SQLiteDatabase, _ edit: inout Edit) throws {
        edit.erases = true
        edit.unindexed += 1
        if edit.unindexed > Self.erasedOneByOne { try stopErasingIndex(in: database) }
        try database.run("DELETE FROM search WHERE rowid = ?", id)
    }
}
