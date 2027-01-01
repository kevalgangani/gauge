import AppKit

/// Decides what goes on the clipboard for the items that are pasted or copied from the history.
enum ClipJoiner {
    /// What the clipboard gets.
    enum Result: Equatable {
        /// These forms, or these files. Neither when nothing is left of the items.
        case one([ClipForm], [URL])
        /// The items can't be on the clipboard together.
        case oneByOne
    }

    /// Puts `clips` together in their order. One keeps all its forms, files stay files, and everything with a text
    /// becomes one text. `plainText` leaves only text, also of files; a picture has none and stays what it is.
    /// `removesTracking` cleans what is a link, and not a text with links in it.
    static func join(
        _ clips: [Copied], plainText: Bool, separator: Separator, removesTracking: Bool
    ) -> Result {
        guard let first = clips.first else { return .one([], []) }
        if !plainText, clips.allSatisfy({ $0.kind == .files }) { return .one([], urls(of: clips)) }
        if clips.count == 1, !plainText || first.kind == .image {
            return .one(removesTracking && first.kind == .link ? formsWithoutTracking(of: first) : first.forms, [])
        }
        guard clips.allSatisfy({ $0.kind != .image && (plainText || $0.kind != .files) }) else { return .oneByOne }
        let texts = clips.map { clip in
            switch clip.kind {
            case .link: removesTracking ? LinkCleaner.cleaned(clip.text) : clip.text
            case .files: clip.text.split(separator: "\n").joined(separator: separator.text)
            case .text, .color, .image: clip.text
            }
        }
        let text = Data(texts.joined(separator: separator.text).utf8)
        return .one([ClipForm(type: NSPasteboard.PasteboardType.string.rawValue, data: text)], [])
    }

    /// The files that can still be found, without asking the user for anything or mounting a disk.
    private static func urls(of clips: [Copied]) -> [URL] {
        clips.flatMap(\.forms).compactMap { form in
            var isStale = false
            return try? URL(
                resolvingBookmarkData: form.data, options: [.withoutUI, .withoutMounting],
                bookmarkDataIsStale: &isStale)
        }
    }

    // MARK: Tracking

    private static func formsWithoutTracking(of link: Copied) -> [ClipForm] {
        let clean = LinkCleaner.cleaned(link.text)
        return link.forms.compactMap { form in
            switch NSPasteboard.PasteboardType(form.type) {
            case .URL:
                // It can be written in another way than the text.
                return String(data: form.data, encoding: .utf8).map {
                    ClipForm(type: form.type, data: Data(LinkCleaner.cleaned($0).utf8))
                }
            case _ where clean == link.text: return form
            case .string: return replacing(link.text, with: clean, in: form)
            default:
                // HTML writes & as &amp;.
                let (escaped, cleanEscaped) = (Self.escaped(link.text), Self.escaped(clean))
                let new = replacing(escaped, with: cleanEscaped, in: replacing(link.text, with: clean, in: form))
                // Rather no styles than a link that still tracks: it may be there in another way of writing.
                return new == form || holdsTracking(new, of: link) ? nil : new
            }
        }
    }

    private static func escaped(_ address: String) -> String { address.replacingOccurrences(of: "&", with: "&amp;") }

    private static func replacing(_ address: String, with clean: String, in form: ClipForm) -> ClipForm {
        guard let text = String(data: form.data, encoding: .isoLatin1) else { return form }
        let new = text.replacingOccurrences(of: bytes(address), with: bytes(clean), options: .literal)
        return new.data(using: .isoLatin1).map { ClipForm(type: form.type, data: $0) } ?? form
    }

    private static func holdsTracking(_ form: ClipForm, of link: Copied) -> Bool {
        let text = String(data: form.data, encoding: .isoLatin1) ?? ""
        return LinkCleaner.tracking(in: link.text).contains { text.contains(bytes($0)) }
    }

    /// `text` with one character for each of its bytes. So forms in any encoding can be searched, and the rest of
    /// them stays as it is.
    private static func bytes(_ text: String) -> String {
        String(data: Data(text.utf8), encoding: .isoLatin1) ?? text
    }
}

extension Separator {
    /// What it puts between two texts.
    fileprivate var text: String {
        switch self {
        case .newLine: "\n"
        case .space: " "
        case .comma: ", "
        case .nothing: ""
        }
    }
}
