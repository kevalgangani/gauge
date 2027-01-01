/// What a link leads to, for its card.
struct LinkPreview: Equatable, Sendable {
    /// How far it got. The words are saved, so they never change.
    enum State: String, CaseIterable, Sendable {
        /// It is still to be fetched.
        case waiting
        /// There is a picture.
        case ready
        /// The page has no picture.
        case noImage
        /// The page couldn't be read.
        case unreachable
        /// The link isn't one that Gauge opens.
        case skipped
    }

    var state: State
    var title: String?
    var site: String
    /// The name of the picture's file. The store makes it; ``ClipStore/previewFile(_:)`` says where it is.
    var imageFile: String?
    /// The name of the file of the site's icon, as ``imageFile``.
    var iconFile: String?
    /// How often it was tried.
    var tries: Int
}
