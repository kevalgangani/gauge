import CryptoKit
import Foundation

/// One form of what was copied, as the pasteboard has it: its type and its data.
struct ClipForm: Equatable, Sendable {
    let type: String
    let data: Data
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
    let forms: [ClipForm]
    var source: ClipSource
    /// Whether it looks like a password, a key or a card number, and is shown only when asked for.
    var isSecret = false

    /// How much room it takes.
    var byteCount: Int { forms.reduce(0) { $0 + $1.data.count } }

    /// Tells whether the same was copied before: the SHA-256 of the kind, a zero, and the text or the picture.
    var digest: Data {
        var hash = SHA256()
        hash.update(data: Data(kind.rawValue.utf8))
        hash.update(data: Data([0]))
        hash.update(data: kind == .image ? forms.first?.data ?? Data() : Data(text.utf8))
        return Data(hash.finalize())
    }
}
