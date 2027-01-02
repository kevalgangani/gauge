import AppKit
import CryptoKit
import Foundation

/// One form of what was copied, as the pasteboard has it: its type and its data.
struct ClipForm: Equatable, Sendable {
    let type: String
    let data: Data

    /// The text without styles among `forms`.
    static func text(in forms: [ClipForm]) -> Data? {
        forms.first { $0.type == NSPasteboard.PasteboardType.string.rawValue }?.data
    }
}

/// Where something was copied.
struct ClipSource: Equatable, Sendable {
    /// The app's bundle id, if it is known.
    var bundleID: String?
    /// The app's name; nil when only its id is known.
    var name: String?
    /// Whether it came from another device, such as an iPhone. Which app it was there isn't known.
    var isOtherDevice = false
}

/// Something that was copied, as it goes into the history.
struct Copied: Equatable, Sendable {
    let kind: ClipKind
    /// The text, the address, the color as `#RRGGBB` or `#RRGGBBAA`, or the names of the files, one per line.
    /// Empty for an image.
    let text: String
    /// What goes back on the clipboard. For files, the data of each is a bookmark and not what the type says.
    var forms: [ClipForm]
    var source: ClipSource
    /// Whether it looks like a password, a key or a card number, and is shown only when asked for.
    var isSecret = false
    /// Tells whether the same was copied before: the SHA-256 of the kind, a zero, and the main content. That is
    /// the picture, the paths of the files with a zero between them, and for anything else the text.
    let digest: Data
    /// Its files as they were found, for one that is about to be pasted or copied. Empty until somebody looked.
    var found = FoundFiles()

    /// How much room it takes.
    var byteCount: Int { forms.reduce(0) { $0 + $1.data.count } }

    /// Anything but files: their names alone don't tell them apart, so they have an `init` of their own.
    init(kind: ClipKind, text: String, forms: [ClipForm], source: ClipSource) {
        let main = kind == .image ? forms.first?.data ?? Data() : Data(text.utf8)
        self.init(kind: kind, text: text, forms: forms, source: source, main: main)
    }

    /// Files, each with the bookmark that finds it again.
    init(files: [(url: URL, bookmark: Data)], source: ClipSource) {
        self.init(
            kind: .files, text: files.map(\.url.lastPathComponent).joined(separator: "\n"),
            forms: files.map { ClipForm(type: NSPasteboard.PasteboardType.fileURL.rawValue, data: $0.bookmark) },
            source: source, main: Self.paths(of: files.map(\.url)))
    }

    /// One that was saved, with the digest it had: bookmarks don't give the paths back that it was made of.
    init(
        saved kind: ClipKind, text: String, forms: [ClipForm], source: ClipSource, isSecret: Bool, digest: Data
    ) {
        self.kind = kind
        self.text = text
        self.forms = forms
        self.source = source
        self.isSecret = isSecret
        self.digest = digest
    }

    private init(kind: ClipKind, text: String, forms: [ClipForm], source: ClipSource, main: Data) {
        self.kind = kind
        self.text = text
        self.forms = forms
        self.source = source
        digest = Self.digest(of: kind, main)
    }

    /// The ``digest`` that these files have.
    static func digest(of files: [URL]) -> Data { digest(of: .files, paths(of: files)) }

    private static func digest(of kind: ClipKind, _ main: Data) -> Data {
        var hash = SHA256()
        hash.update(data: Data(kind.rawValue.utf8) + [0])
        hash.update(data: main)
        return Data(hash.finalize())
    }

    private static func paths(of files: [URL]) -> Data {
        Data(files.map(\.standardizedFileURL.path).joined(separator: "\0").utf8)
    }
}
