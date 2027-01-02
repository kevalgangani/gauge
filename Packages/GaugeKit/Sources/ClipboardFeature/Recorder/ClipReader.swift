import AppKit

/// Makes one item for the history of what is on a pasteboard, or refuses it.
///
/// It looks at the types first, and asks only for the data it keeps: an app may make each form at the moment it
/// is asked for, and a form nobody wants can be large.
///
/// It reads on the main thread only. Within an app all ways to a clipboard share one object, which isn't made for
/// several threads: reading it on one and writing it on another ends Gauge now and then.
@MainActor
struct ClipReader {
    /// Marks what Gauge put on the clipboard from the history, so it isn't saved again.
    static let ownType = NSPasteboard.PasteboardType("io.github.keval6706.gauge.clipboard")
    /// Holds the bundle id of the app something was copied in, if that app says so.
    static let sourceType = NSPasteboard.PasteboardType("org.nspasteboard.source")
    /// Marks what came from another device.
    nonisolated static let remoteType = NSPasteboard.PasteboardType("com.apple.is-remote-clipboard")
    /// The most bytes an item may have.
    static let sizeLimit = 50_000_000
    /// The limit of this reader. Tests have a smaller one.
    var limit = Self.sizeLimit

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

    /// Ends the reading of what is larger than ``sizeLimit``.
    private struct TooLarge: Error {}

    /// Reads `board`, where something was just copied while the app `front` was in front.
    func read(_ board: NSPasteboard, front: ClipSource, rules: IgnoreRules) -> Result {
        let count = board.changeCount
        // These items answer nothing more once something else is copied, so what is read is from one copy.
        let items = board.pasteboardItems ?? []
        guard let source = allowedSource(of: items, front: front, rules: rules) else { return .skipped }
        let content: (copied: Copied, texts: [String])?
        do { content = try self.content(of: items, source: source) } catch { return .skipped }
        guard let content else { return .nothing }
        guard content.copied.byteCount <= limit else { return .skipped }
        guard var kept = rules.applied(to: content.copied, texts: content.texts) else { return .skipped }
        // An app may add its mark after the text, to the same copy and without changing the count. So the marks
        // are looked at again. After another copy they can't be.
        guard let source = allowedSource(of: board.pasteboardItems ?? [], front: front, rules: rules),
            board.changeCount == count
        else { return .skipped }
        kept.source = source
        return .copied(kept)
    }

    /// Reads the first form that Gauge would want, without keeping it, and says whether there was anything. For having
    /// macOS ask, which it may do for each form that is read. Not even this is read of what its types or the app in
    /// front forbid to save.
    func readOneForm(of board: NSPasteboard, front: ClipSource, rules: IgnoreRules) -> Bool {
        let items = board.pasteboardItems ?? []
        let types = Set(items.flatMap(\.types))
        guard !types.contains(Self.ownType), !rules.skips(types: types.map(\.rawValue)), !rules.skips(front),
            let wanted = ([.string, .fileURL] + Self.pictureTypes + [.color, .URL, .rtf, .html]).first(
                where: types.contains),
            let item = items.first(where: { $0.types.contains(wanted) })
        else { return false }
        return form(wanted, of: item) != nil
    }

    /// Where what is on `board` is from, as its marks say now; nil when it mustn't be saved. Nothing of the content
    /// is read. To be asked right before saving what was read: an app may add a mark that late.
    func source(on board: NSPasteboard, front: ClipSource, rules: IgnoreRules) -> ClipSource? {
        allowedSource(of: board.pasteboardItems ?? [], front: front, rules: rules)
    }

    /// Where `items` are from; nil when they mustn't be saved. No more than the types is read of an
    /// item that they forbid to save.
    private func allowedSource(of items: [NSPasteboardItem], front: ClipSource, rules: IgnoreRules) -> ClipSource? {
        let types = Set(items.flatMap(\.types))
        guard !types.contains(Self.ownType), !rules.skips(types: types.map(\.rawValue)) else { return nil }
        let source = source(of: items, types: types, front: front)
        // The app in front counts beside the one that is named: Copy Text can read a password off another app.
        // It has nothing to do with what came from another device.
        guard !rules.skips(source), source.isOtherDevice || !rules.skips(front) else { return nil }
        return source
    }

    /// The app that says it was it, otherwise the one in front, unless it came from another device.
    private func source(
        of items: [NSPasteboardItem], types: Set<NSPasteboard.PasteboardType>, front: ClipSource
    ) -> ClipSource {
        let marked = items.lazy.compactMap { $0.string(forType: Self.sourceType) }
            .map { $0.trimmingCharacters(in: .blankOrNUL) }.first { !$0.isEmpty }
        if types.contains(Self.remoteType) { return ClipSource(bundleID: marked, isOtherDevice: true) }
        guard let marked, marked != front.bundleID else { return front }
        return ClipSource(bundleID: marked)
    }

    /// The first kind that fits: files, a picture without text, a color, a link, a text. With a text come the
    /// texts it was put together from.
    private func content(of items: [NSPasteboardItem], source: ClipSource) throws -> (Copied, [String])? {
        let files = items.compactMap(fileURL)
        if !files.isEmpty { return try copied(files, source: source).map { ($0, []) } }
        let texts = try texts(in: items) { $0.string(forType: .string) }
        if texts.isEmpty, let picture = picture(in: items) {
            try checkSize(picture.data.count)
            return (Copied(kind: .image, text: "", forms: [picture], source: source), [])
        }
        if let color = color(in: items, source: source) { return (color, []) }
        if !texts.isEmpty { return try copied(texts, styles: [.rtf, .html], source: source) }
        // Some apps copy a link as an address only.
        let addresses = try self.texts(in: items, read: Self.address)
        return addresses.isEmpty ? nil : try copied(addresses, styles: [.URL, .rtf, .html], source: source)
    }

    private func checkSize(_ size: Int) throws { if size > limit { throw TooLarge() } }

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
    private func copied(_ files: [URL], source: ClipSource) throws -> Copied? {
        var kept: [(url: URL, bookmark: Data)] = []
        var size = 0
        for file in files {
            guard let bookmark = try? file.bookmarkData() else { continue }
            size += bookmark.count
            try checkSize(size)
            kept.append((file, bookmark))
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

    /// The text of an item, and the item for its styles.
    private typealias ItemText = (item: NSPasteboardItem, text: String)

    private func texts(in items: [NSPasteboardItem], read: (NSPasteboardItem) -> String?) throws -> [ItemText] {
        var texts: [ItemText] = []
        var size = 0
        for item in items {
            guard let text = read(item), !Self.isBlank(text) else { continue }
            size += text.utf8.count + (texts.isEmpty ? 0 : 1)
            try checkSize(size)
            texts.append((item, text))
        }
        return texts
    }

    /// One item of `texts`, with the forms `styles` if there is only one: those of several can't be put together.
    private func copied(
        _ texts: [ItemText], styles: [NSPasteboard.PasteboardType], source: ClipSource
    ) throws -> (Copied, [String]) {
        let text = texts.map(\.text).joined(separator: "\n")
        var forms = [ClipForm(type: NSPasteboard.PasteboardType.string.rawValue, data: Data(text.utf8))]
        if texts.count == 1 {
            var size = text.utf8.count
            for style in styles {
                guard let form = form(style, of: texts[0].item) else { continue }
                size += form.data.count
                try checkSize(size)
                forms.append(form)
            }
        }
        let (kind, main) = ClipKind.find(in: text)
        let parts = texts.count > 1 ? texts.map(\.text) : []
        return (Copied(kind: kind, text: main, forms: forms, source: source), parts)
    }

    private static func isBlank(_ text: String) -> Bool { text.allSatisfy(\.isWhitespace) }

    /// The web address `item` has as such.
    private static func address(in item: NSPasteboardItem) -> String? {
        item.string(forType: .URL).flatMap { ClipKind.isLink($0) ? $0 : nil }
    }
}
