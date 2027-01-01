import Foundation

/// How much is in the history, for the Settings pages.
struct HistoryContents: Equatable, Sendable {
    /// A collection, and how many items are in it.
    struct Collection: Identifiable, Equatable, Sendable {
        let collection: ClipCollection
        let count: Int
        var id: Int64 { collection.id }
    }

    /// How many items there are, those in collections and the pinned ones included.
    var count = 0
    /// How much room they take, reckoned as for the limit.
    var bytes: Int64 = 0
    /// The collections, the oldest first.
    var collections: [Collection] = []
}

extension ClipStore {
    /// Opens the history if need be and looks at what is in it, in one turn of the store. Also says whether
    /// it was open.
    func openAndCount() -> (wasOpen: Bool, result: Result<HistoryContents, any Error>) {
        let wasOpen = isOpen
        let result = Result {
            try open()
            return try contents()
        }
        return (wasOpen, result)
    }

    private func contents() throws -> HistoryContents {
        let collections = try collections()
        return try reading { database in
            let (count, bytes) =
                try database.rows(
                    // not a text: SQL
                    """
                    SELECT COUNT(*), COALESCE(SUM(clips.byteCount + indexBytes + COALESCE(previews.byteCount, 0)), 0)
                    FROM clips LEFT JOIN previews ON clip = id
                    """
                ) { (Int($0.int64(at: 0)), $0.int64(at: 1)) }.first ?? (0, 0)
            let counts = try database.rows(
                "SELECT collection, COUNT(*) FROM clips WHERE collection IS NOT NULL GROUP BY collection"
            ) { ($0.int64(at: 0), Int($0.int64(at: 1))) }
            let countOf = Dictionary(uniqueKeysWithValues: counts)
            return HistoryContents(
                count: count, bytes: bytes,
                collections: collections.map { .init(collection: $0, count: countOf[$0.id] ?? 0) })
        }
    }
}
