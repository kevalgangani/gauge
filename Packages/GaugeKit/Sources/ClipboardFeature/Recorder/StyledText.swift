import AppKit

/// The text in a form with styles, to look for words in it. Nothing is fetched for it.
enum StyledText {
    /// The longest form that is read, in bytes. It is read on the main thread.
    static let sizeLimit = 5_000_000

    /// The text `form` shows, as ``comparable(_:)`` makes it; nil when it can't be read safely.
    static func text(of form: ClipForm) -> String? {
        guard form.data.count <= sizeLimit else { return nil }
        let text =
            switch NSPasteboard.PasteboardType(form.type) {
            case .rtf: rtfText(form.data)
            case .html: HTMLText.text(of: form.data)
            default: String?.none
            }
        return text.map(comparable)
    }

    /// `text` with one space wherever it has space of any kind, and without characters nobody sees, such as soft
    /// hyphens.
    static func comparable(_ text: String) -> String {
        var result = String.UnicodeScalarView()
        var isAfterSpace = true
        for scalar in text.unicodeScalars {
            if scalar.properties.isWhitespace {
                if !isAfterSpace { result.append(" ") }
                isAfterSpace = true
            } else if scalar.isASCII || !scalar.properties.isDefaultIgnorableCodePoint {
                result.append(scalar)
                isAfterSpace = false
            }
        }
        return String(result)
    }

    /// AppKit reads RTF by itself. HTML it would hand to WebKit, which opens what the page names.
    private static func rtfText(_ data: Data) -> String? {
        guard data.starts(with: Data(#"{\rtf"#.utf8)) else { return nil }
        let options = [NSAttributedString.DocumentReadingOptionKey.documentType: NSAttributedString.DocumentType.rtf]
        return try? NSAttributedString(data: data, options: options, documentAttributes: nil).string
    }
}
