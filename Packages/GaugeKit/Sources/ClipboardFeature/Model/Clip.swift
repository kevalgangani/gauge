import Foundation

/// One item of the history, as its card shows it. Its whole content is read only when it is needed.
struct Clip: Identifiable, Equatable, Sendable {
    /// The most characters ``excerpt`` has.
    static let excerptLimit = 2_000

    /// Never given to another item, even after this one is deleted.
    let id: Int64
    let kind: ClipKind
    /// The start of its text, at most 2,000 characters.
    var excerpt: String
    /// The name the user gave it.
    var name: String?
    var source: ClipSource
    /// When it was last copied or used.
    var date: Date
    var isPinned: Bool
    /// The one collection it is in, if any.
    var collectionID: Int64?
    /// Whether it is hidden: its text is shown only when asked for, and the search doesn't find it.
    var isSecret: Bool
    /// Whether it has fonts and colors that plain text loses.
    var hasStyles: Bool
    /// How much room its content takes.
    var byteCount: Int
    /// How long its whole text is.
    var characterCount: Int
    /// The size of a picture, as it is shown.
    var pixelSize: CGSize?
    /// The text in a picture: nil until it was looked for, and empty when there is none.
    var imageText: String?
    /// What the link leads to; nil when previews are off.
    var preview: LinkPreview?

    /// The same without anything of what was copied, not even how long it is. This is what is shown of a hidden one.
    var withoutContent: Clip {
        var clip = self
        (clip.excerpt, clip.imageText, clip.preview, clip.pixelSize) = ("", nil, nil, nil)
        (clip.byteCount, clip.characterCount) = (0, 0)
        return clip
    }
}

/// Which part of the history is listed.
enum ClipFilter: Equatable, Sendable {
    case all, pinned
    case collection(Int64)
}

/// What the panel lists.
struct PanelQuery: Equatable {
    var filter = ClipFilter.all
    var kind: ClipKind?
    var search = ""
}
