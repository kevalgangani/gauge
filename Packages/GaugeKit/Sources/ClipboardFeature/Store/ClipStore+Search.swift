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

    /// Those of `ids` that are there, in the order of the list.
    func clips(_ ids: [Int64]) throws -> [Clip] {
        try reading { database in
            let list = ids.map { String($0) }.joined(separator: ",")
            return try database.rows(
                // not a text: SQL
                "\(Self.selectClips) WHERE clips.id IN (SELECT value FROM json_each(?)) ORDER BY position DESC",
                "[\(list)]", read: Self.clip(from:))
        }
    }

    /// At most `limit` items that come after the item `last`, or the first ones when that is nil, and how many come
    /// after those. All in one step, so they fit together. `last` needn't be of `filter`, `kind` and `matching` any
    /// more; nil when it is gone.
    func clips(
        _ filter: ClipFilter, kind: ClipKind?, matching: String, after last: Int64?, limit: Int
    ) throws -> (clips: [Clip], left: Int)? {
        var offset = 0
        if let last {
            guard try clip(last) != nil else { return nil }
            offset = try count(filter, kind: kind, matching: matching, downTo: last)
        }
        let found = try clips(filter, kind: kind, matching: matching, offset: offset, limit: limit)
        guard found.count == limit else { return (found, 0) }
        return (found, try count(filter, kind: kind, matching: matching) - offset - found.count)
    }

    /// How many items ``clips(_:kind:matching:offset:limit:)`` can list, or those of them down to the place of `last`.
    func count(_ filter: ClipFilter, kind: ClipKind?, matching: String, downTo last: Int64? = nil) throws -> Int {
        var (condition, values) = Self.condition(filter, kind: kind, matching: matching)
        if let last {
            // not a text: SQL
            condition += " AND position >= (SELECT position FROM clips WHERE id = ?)"
            values.append(last)
        }
        return try reading { database in
            try database.rows("SELECT COUNT(*) FROM clips WHERE \(condition)", values: values) {
                Int($0.int64(at: 0))
            }.first ?? 0
        }
    }

    /// How many items of the whole list there are from its start to the last of `ids`, with that one; 0 when none of
    /// them is there.
    func depth(of ids: [Int64]) throws -> Int {
        try reading { database in
            let places = try ids.compactMap { id in
                try database.rows("SELECT position FROM clips WHERE id = ?", id) { $0.int64(at: 0) }.first
            }
            guard let last = places.min() else { return 0 }
            return try database.rows("SELECT COUNT(*) FROM clips WHERE position >= ?", last) {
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

    /// How many bytes of a text, in UTF-8, the search knows. Indexing is most of the work of saving, and a text of
    /// 48 MB would keep the store busy for many seconds.
    static let indexedLength = 500_000

    /// How much room a byte takes in `search`, where the text is once more beside its pieces. Measured with SQLite
    /// 3.54 in texts of 60 to 60,000 bytes: 3.5 to 5.9 for prose, and 4.1 to 5.7 for random words, not counting what
    /// a rewrite of the file gives back.
    private static let indexFactor = 5

    /// Brings what the search knows of `id` up to date: nothing when it is hidden.
    func index(_ id: Int64, in database: SQLiteDatabase, _ edit: inout Edit) throws {
        guard let clip = try clip(id, in: database) else { return }
        let old = try database.rows("SELECT content FROM search WHERE rowid = ?", id) { $0.text(at: 0) }.first
        var new: String?
        if !clip.isSecret {
            let parts = [
                clip.name, clip.source.name, clip.preview?.title, clip.preview?.site, clip.imageText,
                try indexedText(of: id, in: database) ?? clip.excerpt,
            ]
            // No word of a query has a new line in it, so none is found across two of them.
            new = Self.folded(parts.compactMap(\.self).joined(separator: "\n"))
        }
        guard old != new else { return }
        if old != nil { try unindex(id, in: database, &edit) }
        if let new { try database.run("INSERT INTO search(rowid, content) VALUES (?, ?)", id, new) }
        let size = (new?.utf8.count ?? 0) * Self.indexFactor
        try database.run("UPDATE clips SET indexBytes = ? WHERE id = ?", size, id)
    }

    /// The start of the text of `id`, without reading the rest of it; nil when its file is gone or can't be read,
    /// which is no reason for the item not to be found by all else.
    private func indexedText(of id: Int64, in database: SQLiteDatabase) throws -> String? {
        // One byte more tells whether the text goes on.
        let limit = Self.indexedLength + 1
        let own = try database.rows(
            "SELECT substr(CAST(text AS BLOB), 1, ?) FROM clips WHERE id = ? AND text IS NOT NULL", limit, id
        ) { $0.data(at: 0) }
        if let own = own.first { return Self.start(of: own) }
        let form = try database.rows(
            "SELECT substr(data, 1, ?), file FROM forms WHERE clip = ? AND ordinal = 0", limit, id
        ) { row in
            guard let name = row.optionalText(at: 1) else { return row.data(at: 0) as Data? }
            return try? files.read(ClipFiles.File(folder: .blobs, name: name), limit: limit)
        }
        return form.first?.map(Self.start(of:))
    }

    /// The text in `data`, which has one byte more than is indexed if the text goes on: then it ends before the
    /// character that may be cut in two.
    private static func start(of data: Data) -> String {
        let bytes = [UInt8](data)
        var end = min(bytes.count, indexedLength)
        // not the first byte of a letter
        while end < bytes.count, end > 0, bytes[end] & 0xC0 == 0x80 { end -= 1 }
        // The bytes are from a text, and cut between two letters.
        // swiftlint:disable:next optional_data_string_conversion
        var text = String(decoding: bytes[..<end], as: UTF8.self)
        // An accent of the last one may be what comes next.
        if end < bytes.count { text.removeLast() }
        return text
    }

    /// Takes `id` out of the search, if it is in there. Pieces of its text stay in the file until it is rewritten.
    func unindex(_ id: Int64, in database: SQLiteDatabase, _ edit: inout Edit) throws {
        guard try !database.rows("SELECT 1 FROM search WHERE rowid = ?", id, read: { _ in }).isEmpty else { return }
        edit.erases = true
        try database.run("DELETE FROM search WHERE rowid = ?", id)
    }
}
