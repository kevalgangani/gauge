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
}

/// The color of a collection. The words are saved, so they never change.
enum CollectionColor: String, CaseIterable, Sendable {
    case red, orange, yellow, green, mint, blue, purple, pink
}

/// Why a collection can't have a name.
enum CollectionNameError: Error, Equatable {
    /// Another one has it, in this or another case, or a list that is always there.
    case taken
    /// There is nothing in it but space.
    case empty
}
