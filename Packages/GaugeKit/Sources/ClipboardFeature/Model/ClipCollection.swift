import Foundation

/// Items the user keeps together.
struct ClipCollection: Identifiable, Equatable, Sendable {
    let id: Int64
    var name: String
    var color: CollectionColor

    /// Whether `name` is that of a list every history has, in English or in the language Gauge is shown in, and in any
    /// case. `translated`: what they are called in that language.
    static func isReserved(
        _ name: String,
        translated: [String] = [
            String(localized: "History", bundle: .module), String(localized: "Pinned", bundle: .module),
        ]
    ) -> Bool {
        // not a text: the English names, whatever the language
        let names = ["History", "Pinned"] + translated
        return names.contains { ClipStore.folded($0) == ClipStore.folded(name) }
    }

    /// Why a collection can't be called `name` beside `collections`; nil when it can. `id` is the one that is renamed,
    /// if any.
    static func nameError(
        _ name: String, for id: Int64?, among collections: [ClipCollection]
    ) -> CollectionNameError? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return .empty }
        let isTaken = collections.contains { $0.id != id && ClipStore.folded($0.name) == ClipStore.folded(name) }
        return isTaken || isReserved(name) ? .taken : nil
    }
}

/// The color of a collection. The words are saved, so they never change.
enum CollectionColor: String, CaseIterable, Sendable {
    case red, orange, yellow, green, mint, blue, purple, pink

    /// The color a new collection has at first: one that none of `collections` has, or else each in turn.
    static func next(after collections: [ClipCollection]) -> CollectionColor {
        let used = collections.map(\.color)
        return allCases.first { !used.contains($0) } ?? allCases[used.count % allCases.count]
    }
}

/// Why a collection can't have a name.
enum CollectionNameError: Error, Equatable {
    /// Another one has it, in this or another case, or a list that is always there.
    case taken
    /// There is nothing in it but space.
    case empty
}
