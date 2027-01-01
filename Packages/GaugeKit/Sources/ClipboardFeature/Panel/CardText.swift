import Foundation

/// What a card says of its item, on the screen and to VoiceOver. Of a hidden one, nothing of its content.
@MainActor
enum CardText {
    /// How much of a text VoiceOver reads for a card, in characters.
    static let titleLimit = 200
    /// How many files it names.
    private static let namedFiles = 3

    // MARK: For VoiceOver

    /// The whole card in words, such as "Link, Destinations on the rise, from Safari, 2 minutes ago".
    ///
    /// `app`: the name of the app it is from, if it is known. `collection`: the name of the one it is in.
    static func spoken(
        _ clip: Clip, _ state: CardState, app: String?, matching: String, collection: String?, now: Date
    ) -> String {
        var phrases = [state.isHidden ? hiddenName(of: clip.kind) : name(of: clip.kind)]
        let title = clip.name ?? title(of: clip, isHidden: state.isHidden)
        if !title.isEmpty { phrases.append(title) }
        if !state.isHidden, let text = clip.imageText, let found = FoundText(in: text, matching: matching) {
            phrases.append(String(localized: "text in image: \(found.parts.map(\.text).joined())", bundle: .module))
        }
        if state.isMissing { phrases.append(String(localized: "can't be found", bundle: .module)) }
        if clip.isPinned { phrases.append(String(localized: "pinned", bundle: .module)) }
        if let collection { phrases.append(String(localized: "in \(collection)", bundle: .module)) }
        if clip.source.isOtherDevice {
            phrases.append(String(localized: "from another device", bundle: .module))
        } else if let app {
            phrases.append(String(localized: "from \(app)", bundle: .module))
        }
        phrases.append(time(clip.date, now: now, isSpoken: true))
        return phrases.formatted(.list(type: .and, width: .narrow))
    }

    /// The start of its content on one line; empty for a picture, and for a hidden item.
    static func title(of clip: Clip, isHidden: Bool) -> String {
        guard !isHidden else { return "" }
        switch clip.kind {
        case .image: return ""
        case .text, .color: return start(of: clip.excerpt)
        case .link: return start(of: linkTitle(of: clip) ?? site(of: clip.excerpt))
        case .files:
            let names = fileNames(of: clip)
            let more = names.count > namedFiles ? [moreFiles(than: namedFiles, in: clip)] : []
            return (names.prefix(namedFiles) + more).joined(separator: ", ")
        }
    }

    private static func start(of text: String) -> String {
        let start = text.prefix(titleLimit)
        let words = start.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return start.endIndex < text.endIndex ? words + "…" : words
    }

    static func name(of kind: ClipKind) -> String {
        switch kind {
        case .text: String(localized: "Text", bundle: .module)
        case .link: String(localized: "Link", bundle: .module)
        case .image: String(localized: "Image", bundle: .module)
        case .files: String(localized: "Files", bundle: .module)
        case .color: String(localized: "Color", bundle: .module)
        }
    }

    static func hiddenName(of kind: ClipKind) -> String {
        switch kind {
        case .text: String(localized: "Hidden text", bundle: .module)
        case .link: String(localized: "Hidden link", bundle: .module)
        case .image, .files, .color: String(localized: "Hidden item", bundle: .module)
        }
    }

    // MARK: Time

    private static let formatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.dateTimeStyle = .named
        return formatter
    }()

    /// How long ago `date` was, in the system's words. What is younger than a minute is from now, as this is brought
    /// up to date only once a minute.
    static func time(
        _ date: Date, now: Date, isSpoken: Bool = false, locale: Locale = .autoupdatingCurrent
    ) -> String {
        formatter.locale = locale
        formatter.unitsStyle = isSpoken ? .full : .short
        formatter.formattingContext = isSpoken ? .middleOfSentence : .beginningOfSentence
        return formatter.localizedString(for: now.timeIntervalSince(date) < 60 ? now : date, relativeTo: now)
    }

    // MARK: Links

    /// The title of the page, if it is known.
    static func linkTitle(of clip: Clip) -> String? {
        guard let preview = clip.preview, [.ready, .noImage].contains(preview.state) else { return nil }
        let title = preview.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return title.isEmpty ? nil : title
    }

    /// The name of the site that `address` leads to. It is the one the browser would open, and not what a page says.
    static func site(of address: String) -> String {
        guard let host = URL(string: address)?.host()?.lowercased(), !host.isEmpty else { return address }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// The address of a link as its card shows it. One that Gauge doesn't open can have a key to an account in it, so
    /// what it carries is covered.
    static func address(of clip: Clip) -> String {
        guard clip.preview?.state == .skipped else { return clip.excerpt }
        var (rest, covered) = (clip.excerpt[...], "")
        if let scheme = rest.range(of: "://") {
            covered = String(rest[..<scheme.upperBound])
            rest = rest[scheme.upperBound...]
        }
        let host = rest.prefix { !"/?#".contains($0) }
        // not a text: covers the name and password before the site's own name.
        covered += host.lastIndex(of: "@").map { dots(8) + host[$0...] } ?? String(host)
        rest = rest[host.endIndex...]
        let path = rest.prefix { !"?#".contains($0) }
        covered += path
        rest = rest[path.endIndex...]
        if rest.first == "?" {
            let query = rest.dropFirst().prefix { $0 != "#" }
            covered += "?" + query.split(separator: "&").map(coveredItem).joined(separator: "&")
            rest = rest[query.endIndex...]
        }
        return rest.isEmpty ? covered : covered + "#" + dots(8)
    }

    private static func coveredItem(_ item: Substring) -> String {
        item.firstIndex(of: "=").map { item[...$0] + dots(8) } ?? dots(8)
    }

    /// Dots in place of what isn't shown.
    static func dots(_ count: Int) -> String { String(repeating: "•", count: count) }

    // MARK: Files and texts

    static func fileNames(of clip: Clip) -> [String] {
        clip.excerpt.split(separator: "\n").map(String.init)
    }

    /// How many files there are beside the first `shown`. Of very many, the names aren't all known here.
    static func moreFiles(than shown: Int, in clip: Clip) -> String {
        guard clip.characterCount <= Clip.excerptLimit else { return String(localized: "and more", bundle: .module) }
        return String(localized: "and \(fileNames(of: clip).count - shown) more", bundle: .module)
    }

    /// Whether `text` is best read in letters of one width: several lines, and many of them as only code has them.
    static func looksLikeCode(_ text: String) -> Bool {
        let lines = text.split(separator: "\n").prefix(20).filter { !$0.allSatisfy(\.isWhitespace) }
        let marked = lines.filter { line in
            guard let first = line.first, let last = line.last(where: { !$0.isWhitespace }) else { return false }
            return "{};".contains(last) || first.isWhitespace && line.contains { "(){}[]=<>;".contains($0) }
        }
        return marked.count >= 2 && marked.count * 3 >= lines.count
    }
}

/// The words of a search where they are in a text, with some of what is around them.
struct FoundText {
    struct Part: Equatable {
        let text: String
        let isFound: Bool
    }

    /// How much is shown before the first found word, and in all.
    private static let length = (before: 24, all: 90)

    let parts: [Part]

    /// Nil when none of the words of `matching` is in `text`.
    init?(in text: String, matching: String) {
        let words = matching.split(whereSeparator: \.isWhitespace)
        guard !words.isEmpty else { return nil }
        let text = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let places = Self.places(of: words, in: text)
        guard let first = places.first else { return nil }
        // Whole words before it, or a part of a very long one.
        var start = text.index(first.lowerBound, offsetBy: -Self.length.before, limitedBy: text.startIndex)
        if let cut = start, cut > text.startIndex {
            start = text[cut..<first.lowerBound].firstIndex(of: " ").map { text.index(after: $0) } ?? cut
        }
        let from = start ?? text.startIndex
        let end = text.index(from, offsetBy: Self.length.all, limitedBy: text.endIndex) ?? text.endIndex
        var parts = from > text.startIndex ? [Part(text: "…", isFound: false)] : []
        var next = from
        for place in places where place.upperBound <= max(end, first.upperBound) {
            if next < place.lowerBound {
                parts.append(Part(text: String(text[next..<place.lowerBound]), isFound: false))
            }
            parts.append(Part(text: String(text[place]), isFound: true))
            next = place.upperBound
        }
        if next < end { parts.append(Part(text: String(text[next..<end]), isFound: false)) }
        if max(next, end) < text.endIndex { parts.append(Part(text: "…", isFound: false)) }
        self.parts = parts
    }

    /// Where the words are, one after the other and none over another.
    private static func places(of words: [Substring], in text: String) -> [Range<String.Index>] {
        var places: [Range<String.Index>] = []
        for word in words {
            var rest = text.startIndex..<text.endIndex
            while let place = text.range(of: word, options: .caseInsensitive, range: rest), !place.isEmpty {
                places.append(place)
                rest = place.upperBound..<text.endIndex
            }
        }
        places.sort { ($0.lowerBound, $1.upperBound) < ($1.lowerBound, $0.upperBound) }
        return places.reduce(into: []) { kept, place in
            if kept.last.map({ place.lowerBound >= $0.upperBound }) ?? true { kept.append(place) }
        }
    }
}
