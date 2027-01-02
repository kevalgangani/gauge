import Foundation

/// How much is in the history, for the Settings pages.
struct HistoryContents: Equatable, Sendable {
    /// A collection, and how many items are in it.
    struct Collection: Identifiable, Equatable, Sendable {
        let collection: ClipCollection
        let count: Int
        var id: Int64 { collection.id }
    }

    /// Some of the items: how many, and how much room they take, reckoned as for the limit.
    struct Amount: Equatable, Sendable {
        var count = 0
        var bytes: Int64 = 0
    }

    /// The items that can get too old or too much. The limit counts only these.
    var loose = Amount()
    /// The pinned ones and those in collections.
    var kept = Amount()
    /// Whether there is a history of a newer Gauge too, which was moved aside.
    var hasNewer = false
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
            let amounts = try database.rows(
                // not a text: SQL
                """
                SELECT \(Self.isLoose), COUNT(*),
                    SUM(clips.byteCount + indexBytes + COALESCE(previews.byteCount, 0))
                FROM clips LEFT JOIN previews ON clip = id GROUP BY 1
                """
            ) { ($0.int64(at: 0) == 1, HistoryContents.Amount(count: Int($0.int64(at: 1)), bytes: $0.int64(at: 2))) }
            let counts = try database.rows(
                "SELECT collection, COUNT(*) FROM clips WHERE collection IS NOT NULL GROUP BY collection"
            ) { ($0.int64(at: 0), Int($0.int64(at: 1))) }
            let countOf = Dictionary(uniqueKeysWithValues: counts)
            return HistoryContents(
                loose: amounts.first { $0.0 }?.1 ?? .init(), kept: amounts.first { !$0.0 }?.1 ?? .init(),
                hasNewer: files.hasUnsupported,
                collections: collections.map { .init(collection: $0, count: countOf[$0.id] ?? 0) })
        }
    }

    /// How many more items the next cleaning would delete if `collection` weren't there. They needn't have been in it:
    /// its items count toward the limit then, and the oldest of all go.
    func countLost(without collection: Int64, keepsFor: TimeInterval?, limit: Int) throws -> Int {
        // not a text: SQL
        let isLoose = "NOT isPinned AND (collection IS NULL OR collection = \(collection))"
        let now = Set(try unwanted(keepsFor: keepsFor, limit: limit, where: Self.isLoose))
        return try unwanted(keepsFor: keepsFor, limit: limit, where: isLoose).count { !now.contains($0) }
    }
}
