import Foundation

/// What a card says of a link.
extension CardText {
    /// The title of the page, if it is known.
    static func linkTitle(of clip: Clip) -> String? {
        guard let preview = clip.preview, [.ready, .noImage].contains(preview.state) else { return nil }
        let title = preview.title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return title.isEmpty ? nil : title
    }

    /// The name of the site a link leads to. In one that Gauge doesn't open, what can be a key is covered.
    static func site(of clip: Clip) -> String {
        let site = site(of: clip.excerpt)
        guard isCovered(clip) else { return site }
        // Without a host this is the whole address.
        return site == clip.excerpt ? address(of: clip) : coveredHost(site[...])
    }

    /// The name of the site that `address` leads to. It is the one the browser would open, and not what a page says.
    static func site(of address: String) -> String {
        guard let host = URL(string: address)?.host()?.lowercased(), !host.isEmpty else { return address }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    /// The address of a link as its card shows it, with the password in it covered. One that Gauge doesn't open can
    /// have a key to an account anywhere in it, so only what can't be one is shown. Of a link that was hidden and
    /// that the user wanted to see, it is all there is.
    static func address(of clip: Clip) -> String {
        let text = clip.excerpt
        guard !clip.isSecret else { return text }
        let isCovered = isCovered(clip)
        let start = text.range(of: "://")?.upperBound ?? text.startIndex
        let end = text[start...].firstIndex { "/\\?#".contains($0) } ?? text.endIndex
        var host = text[start..<end]
        var user = ""
        if let sign = host.lastIndex(of: "@") {
            (user, host) = (String(host[...sign]), host[host.index(after: sign)...])
            // not a text: covers the name and the password before the site's own name, or only the password.
            user = isCovered ? dots(8) + "@" : user.firstIndex(of: ":").map { user[...$0] + dots(8) + "@" } ?? user
        }
        let rest = text[end...]
        return text[..<start] + user + (isCovered ? coveredHost(host) + coveredRest(rest) : String(host + rest))
    }

    private static func isCovered(_ clip: Clip) -> Bool { clip.preview?.state == .skipped && !clip.isSecret }

    // MARK: Covering

    /// The last two parts are the site's own, and the ones before can be made for one user.
    private static func coveredHost(_ host: Substring) -> String {
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        // An address in numbers.
        if labels.count == 4, labels.allSatisfy({ UInt8($0.prefix { $0 != ":" }) != nil }) { return String(host) }
        return labels.enumerated().map { index, label in
            index >= labels.count - 2 || label.split(separator: "-").allSatisfy(isHostWord) ? String(label) : dots(8)
        }.joined(separator: ".")
    }

    /// What comes after the host.
    private static func coveredRest(_ rest: Substring) -> String {
        let path = rest.prefix { !"?#".contains($0) }
        let steps = path.prefix { $0 != ";" }
        var covered = steps.split(separator: "/", omittingEmptySubsequences: false)
            .map { isPlain($0) ? String($0) : dots(8) }.joined(separator: "/")
        if steps.endIndex < path.endIndex { covered += ";" + dots(8) }
        var rest = rest[path.endIndex...]
        if rest.first == "?" {
            let query = rest.dropFirst().prefix { $0 != "#" }
            covered += "?" + query.split(separator: "&").map(coveredItem).joined(separator: "&")
            rest = rest[query.endIndex...]
        }
        return rest.isEmpty ? covered : covered + "#" + dots(8)
    }

    /// Its name is shown only if something follows. What ends with the sign itself is no name.
    private static func coveredItem(_ item: Substring) -> String {
        guard let sign = item.firstIndex(of: "="), item.index(after: sign) < item.endIndex else { return dots(8) }
        let name = item[..<sign]
        return name.count <= 2 || isPlain(name) ? name + "=" + dots(8) : dots(8)
    }

    /// Whether `text` is nothing, or one or two words: more of them can be a key made of words.
    private static func isPlain(_ text: Substring) -> Bool {
        let words = text.split(omittingEmptySubsequences: false) { "-_".contains($0) }
        return text.isEmpty || words.count <= 2 && words.allSatisfy(isWord)
    }

    /// Such as "accounts", "www" or "mail2".
    private static func isHostWord(_ text: Substring) -> Bool {
        let digits = text.reversed().prefix(while: \.isNumber).count
        let letters = text.dropLast(digits)
        return digits <= 2 && (isWord(letters) || letters.count <= 4 && letters.allSatisfy(isLowercase))
    }

    /// Whether `text` can be a short word of a language: a few letters that could be spoken. A key that passes for one
    /// by chance is hardly one.
    private static func isWord(_ text: Substring) -> Bool {
        guard (2...12).contains(text.count), text.dropFirst().allSatisfy(isLowercase),
            let first = text.first, first.isASCII, first.isLetter
        else { return false }
        let runs = text.lowercased().split(omittingEmptySubsequences: true) { "aeiouy".contains($0) }
        return runs.allSatisfy { $0.count <= 3 } && runs.reduce(0) { $0 + $1.count } < text.count
    }

    private static func isLowercase(_ letter: Character) -> Bool { ("a"..."z").contains(letter) }
}
