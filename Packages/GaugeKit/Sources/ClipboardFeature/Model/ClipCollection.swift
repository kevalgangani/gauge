/// Items the user keeps together.
struct ClipCollection: Identifiable, Equatable, Sendable {
    let id: Int64
    var name: String
    var color: CollectionColor
}

/// The color of a collection. The words are saved, so they never change.
enum CollectionColor: String, CaseIterable, Sendable {
    case red, orange, yellow, green, mint, blue, purple, pink
}

/// Why a collection can't have a name.
enum CollectionNameError: Error, Equatable {
    /// Another one has it, in this or another case.
    case taken
    /// There is nothing in it but space.
    case empty
}
