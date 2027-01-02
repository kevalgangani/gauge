import AppKit

/// Looks for words in a form with styles. Nothing is fetched for it, and when in doubt the answer is yes: without
/// the form only the styles are lost.
enum StyledText {
    /// The longest form that is read, in bytes. It is read on the main thread.
    static let sizeLimit = 1_000_000

    /// Whether one of `words` may be in `form`, in its text or in the markup around it.
    static func mayHave(_ words: ListedWords, in form: ClipForm) -> Bool {
        guard form.data.count <= sizeLimit else { return true }
        let isRTF = form.type == NSPasteboard.PasteboardType.rtf.rawValue
        guard let texts = isRTF ? RTFText.texts(of: form.data) : HTMLText.texts(of: form.data) else { return true }
        return texts.contains(where: words.mayBeIn)
    }
}
