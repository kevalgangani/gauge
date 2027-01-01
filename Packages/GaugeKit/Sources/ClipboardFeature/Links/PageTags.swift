import Foundation

/// What a page says about itself in its head: its title, and where its pictures and icons are.
///
/// Anyone can have written the page, and it can end anywhere. It is read once from start to end, and nothing in it is
/// run or fetched. The addresses are only http or https ones; whether they may be asked is for ``LinkPolicy`` to say.
struct PageTags: Equatable, Sendable {
    /// As plain text on one line, of at most 300 characters.
    var title: String?
    /// The best first, ``most`` at most.
    var images: [URL]
    /// The best first, ``most`` at most and then `/favicon.ico`, which most sites have without saying so.
    var icons: [URL]

    /// Whether the page was read up to where nothing more of it matters. Otherwise there may be more than is here.
    let isWhole: Bool

    /// The most pictures, and the most icons, that are taken from a page.
    static let most = 5
    private static let longestTitle = 300
    private static let mostScalars = 1_200
    /// The most bytes of a page that are read.
    private static let limit = 1 << 20

    /// Reads the start of the page at `page`. `contentType` is the header of that name.
    ///
    /// Without `isWhole` the page broke off somewhere. What would have come can say how the letters before it are to
    /// be read, and where its addresses begin. So a title counts only if it can be read for certain, and a picture or
    /// icon only with its whole address.
    init(html: Data, contentType: String?, page: URL, isWhole: Bool = true) {
        let content = PageEncoding.prepare(Array(html.prefix(Self.limit)), contentType: contentType)
        let scanner = PageScanner(content.bytes)
        let encoding = content.encoding ?? scanner.encoding
        let isWhole = isWhole || scanner.hasHeadEnd
        self.isWhole = isWhole

        func texts(_ names: [String]) -> [String] {
            names.flatMap { scanner.found[$0] ?? [] }
                .filter { isWhole || encoding != nil || String(bytes: $0, encoding: .utf8) != nil }
                .map { PageCharacters.decoded(PageEncoding.text($0, encoding)) }
        }
        func addresses(_ names: [String], from base: URL?) -> [URL] {
            var result: [URL] = []
            for address in texts(names).compactMap({ Self.address($0, from: base) })
            where result.count < Self.most && !result.contains(address) {
                result.append(address)
            }
            return result
        }
        let base = isWhole ? addresses(["base"], from: page).first ?? page : nil
        title = texts(["og:title", "twitter:title", "title"]).lazy.map(Self.line).first { !$0.isEmpty }
        images = addresses(["og:image:secure_url", "og:image", "twitter:image"], from: base)
        icons = addresses(["apple-touch-icon", "icon"], from: base)
        if let usual = Self.address("/favicon.ico", from: page), !icons.contains(usual) { icons.append(usual) }
    }

    /// What can't be seen but can hide or turn the text around it: marks of direction, and of the order of bytes. The
    /// two that join and part letters stay, as some languages and many emoji need them.
    private static let hidden = Set<UInt32>([0x061C, 0x200E, 0x200F, 0xFEFF]).union(0x202A...0x202E).union(
        0x2066...0x2069)
    /// Copies of ASCII that can't be seen either. Only a few flags, such as Scotland's, are written with them.
    private static let tags: ClosedRange<UInt32> = 0xE0000...0xE007F

    /// `text` on one line, without what is hidden, and cut to its length. Empty if nothing in it can be seen.
    private static func line(_ text: String) -> String {
        var result = String.UnicodeScalarView()
        var hasSpace = false
        let scalars = Array(text.unicodeScalars)
        for (index, scalar) in scalars.enumerated() {
            if scalar.properties.isWhitespace {
                hasSpace = !result.isEmpty
            } else if scalar.properties.generalCategory != .control, !hidden.contains(scalar.value),
                !tags.contains(scalar.value)
            {
                if hasSpace { result.append(" ") }
                hasSpace = false
                result.append(scalar)
                if scalar.value == 0x1F3F4 { result.append(contentsOf: flagTags(in: scalars[(index + 1)...])) }
            }
        }
        let line = cut(String(result))
        return line.unicodeScalars.contains(where: canBeSeen) ? line : ""
    }

    /// The letters that make a black flag the flag of a region, with their end: at most six of them.
    private static func flagTags(in scalars: ArraySlice<Unicode.Scalar>) -> ArraySlice<Unicode.Scalar> {
        let found = scalars.prefix(7).prefix { tags.contains($0.value) }
        guard let end = found.firstIndex(where: { $0.value == tags.upperBound }) else { return [] }
        return found[...end]
    }

    private static func canBeSeen(_ scalar: Unicode.Scalar) -> Bool {
        // The last one is a letter of Braille without dots.
        !scalar.properties.isDefaultIgnorableCodePoint && scalar.properties.generalCategory != .format
            && !scalar.properties.isWhitespace && scalar.value != 0x2800
    }

    /// The first characters of `text`, by their number and by that of their scalars: one can have any number of marks.
    private static func cut(_ text: String) -> String {
        var end = text.startIndex
        var rest = mostScalars
        for index in text.indices.prefix(longestTitle) {
            rest -= text[index].unicodeScalars.count
            if rest < 0 { break }
            end = text.index(after: index)
        }
        return end > text.startIndex ? String(text[..<end]) : String(text.unicodeScalars.prefix(mostScalars))
    }

    private static func address(_ text: String, from base: URL?) -> URL? {
        // Browsers leave these out, also in the middle.
        let text = text.filter { !$0.isNewline && $0 != "\t" }.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty, let url = URL(string: text, relativeTo: base)?.absoluteURL,
            ["http", "https"].contains(url.scheme?.lowercased()), url.host()?.isEmpty == false
        else { return nil }
        return url
    }
}
