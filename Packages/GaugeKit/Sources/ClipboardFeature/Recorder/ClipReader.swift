import AppKit

/// Makes one item for the history of what is on a pasteboard, or refuses it.
///
/// It looks at the types first, and asks only for the data it keeps: an app may make each form at the moment it
/// is asked for, and a form nobody wants can be large.
@MainActor
struct ClipReader {
    /// Marks what Gauge put on the clipboard from the history, so it isn't saved again.
    static let ownType = NSPasteboard.PasteboardType("io.github.keval6706.gauge.clipboard")
    /// Holds the bundle id of the app something was copied in, if that app says so.
    static let sourceType = NSPasteboard.PasteboardType("org.nspasteboard.source")
    /// Marks what came from another device.
    static let remoteType = NSPasteboard.PasteboardType("com.apple.is-remote-clipboard")
    /// The most bytes an item may have.
    static let sizeLimit = 50_000_000

    /// The forms of a picture, the best first. One is kept.
    private static let pictureTypes: [NSPasteboard.PasteboardType] = [
        .png, .init("public.heic"), .init("public.jpeg"), .tiff,
    ]

    /// What became of a copy.
    enum Result: Equatable {
        /// It can be saved.
        case copied(Copied)
        /// There is nothing in it that Gauge keeps.
        case nothing
        /// It mustn't be saved.
        case skipped
    }

    /// Reads `board`, where something was just copied while the app `front` was in front.
    func read(_ board: NSPasteboard, front: ClipSource, rules: IgnoreRules) -> Result {
        // These items answer nothing more once something else is copied. So the types looked at and the data
        // read always belong together, and a password copied in between isn't read.
        let items = board.pasteboardItems ?? []
        let types = Set(items.flatMap(\.types))
        guard !types.contains(Self.ownType) else { return .skipped }
        let source = source(of: items, types: types, front: front)
        guard !rules.skips(types: types.map(\.rawValue), source: source) else { return .skipped }
        guard let copied = content(of: items, source: source) else { return .nothing }
        guard copied.byteCount <= Self.sizeLimit, let kept = rules.applied(to: copied) else { return .skipped }
        return .copied(kept)
    }

    /// The app that says it was it, otherwise the one in front. That one has nothing to do with what came from
    /// another device.
    private func source(
        of items: [NSPasteboardItem], types: Set<NSPasteboard.PasteboardType>, front: ClipSource
    ) -> ClipSource {
        let isRemote = types.contains(Self.remoteType)
        let marked = items.lazy.compactMap { $0.string(forType: Self.sourceType) }.first { !$0.isEmpty }
        if isRemote { return ClipSource(bundleID: marked, isOtherDevice: true) }
        guard let marked, marked != front.bundleID else { return front }
        return ClipSource(bundleID: marked)
    }

    /// The first kind that fits: files, a picture without text, a color, a link, a text.
    private func content(of items: [NSPasteboardItem], source: ClipSource) -> Copied? {
        let files = items.compactMap(fileURL)
        if !files.isEmpty { return copied(files, source: source) }
        var texts = items.compactMap { item in
            item.string(forType: .string).flatMap { Self.isBlank($0) ? nil : (item: item, text: $0) }
        }
        if texts.isEmpty, let picture = picture(in: items) {
            return Copied(kind: .image, text: "", forms: [picture], source: source)
        }
        if let color = color(in: items, source: source) { return color }
        // Some apps copy a link as an address only.
        let isAddress = texts.isEmpty
        if isAddress { texts = items.compactMap { item in Self.address(in: item).map { (item: item, text: $0) } } }
        guard let first = texts.first else { return nil }
        let text = texts.map(\.text).joined(separator: "\n")
        var forms = [ClipForm(type: NSPasteboard.PasteboardType.string.rawValue, data: Data(text.utf8))]
        // The styles of several texts can't be put together.
        if texts.count == 1 {
            let others: [NSPasteboard.PasteboardType] = isAddress ? [.URL, .rtf, .html] : [.rtf, .html]
            forms += others.compactMap { form($0, of: first.item) }
        }
        let (kind, main) = Self.kind(of: text)
        return Copied(kind: kind, text: main, forms: forms, source: source)
    }

    private func form(_ type: NSPasteboard.PasteboardType, of item: NSPasteboardItem) -> ClipForm? {
        guard item.types.contains(type), let data = item.data(forType: type), !data.isEmpty else { return nil }
        return ClipForm(type: type.rawValue, data: data)
    }

    // MARK: Files

    private func fileURL(of item: NSPasteboardItem) -> URL? {
        guard let address = item.string(forType: .fileURL), let url = URL(string: address), url.isFileURL else {
            return nil
        }
        // Some apps give a number in place of the path.
        return (url as NSURL).filePathURL ?? url
    }

    /// References to `files`, without opening them; nil when all are gone.
    private func copied(_ files: [URL], source: ClipSource) -> Copied? {
        let kept = files.compactMap { file in
            (try? file.bookmarkData()).map { (url: file, bookmark: $0) }
        }
        return kept.isEmpty ? nil : Copied(files: kept, source: source)
    }

    // MARK: Pictures and colors

    private func picture(in items: [NSPasteboardItem]) -> ClipForm? {
        for item in items {
            for type in Self.pictureTypes {
                if let form = form(type, of: item) { return form }
            }
        }
        return nil
    }

    /// A color an app copied as such, as from a color well.
    private func color(in items: [NSPasteboardItem], source: ClipSource) -> Copied? {
        guard let form = items.lazy.compactMap({ form(.color, of: $0) }).first,
            let color = NSColor(pasteboardPropertyList: form.data, ofType: .color)?.usingColorSpace(.sRGB)
        else { return nil }
        let parts = [color.redComponent, color.greenComponent, color.blueComponent, color.alphaComponent]
        let bytes = parts.map { Int((min(max($0, 0), 1) * 255).rounded()) }
        let shown = bytes[3] == 255 ? bytes.dropLast() : bytes[...]
        let text = "#" + shown.map { String(format: "%02X", $0) }.joined()
        return Copied(kind: .color, text: text, forms: [form], source: source)
    }

    // MARK: Texts

    private static func isBlank(_ text: String) -> Bool { text.allSatisfy(\.isWhitespace) }

    /// What `text` is, and its main content: a color in one way of writing, an address without the space
    /// around it, and any other text as it is.
    private static func kind(of text: String) -> (ClipKind, String) {
        let word = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if let color = color(word) { return (.color, color) }
        return isLink(word) ? (.link, word) : (.text, text)
    }

    /// `#RGB`, `#RRGGBB` or `#RRGGBBAA` with every digit and in capitals.
    private static func color(_ word: String) -> String? {
        guard word.wholeMatch(of: /#(?:[0-9A-Fa-f]{3}|[0-9A-Fa-f]{6}|[0-9A-Fa-f]{8})/) != nil else { return nil }
        let digits = word.dropFirst().uppercased()
        return "#" + (digits.count == 3 ? digits.map { "\($0)\($0)" }.joined() : digits)
    }

    /// The web address `item` has as such.
    private static func address(in item: NSPasteboardItem) -> String? {
        item.string(forType: .URL).flatMap { isLink($0) ? $0 : nil }
    }

    private static func isLink(_ word: String) -> Bool {
        guard word.prefixMatch(of: /https?:\/\//.ignoresCase()) != nil, !word.contains(where: \.isWhitespace) else {
            return false
        }
        return URL(string: word)?.host()?.isEmpty == false
    }
}
