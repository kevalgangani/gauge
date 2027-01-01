/// What was copied. The words are saved with each item, so they never change.
enum ClipKind: String, CaseIterable, Sendable {
    case text, link, image, files, color
}
