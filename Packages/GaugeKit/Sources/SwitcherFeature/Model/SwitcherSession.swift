import Foundation

/// An open switcher: its entries, the marked one, the typed text and what is being closed.
struct SwitcherSession: Equatable, Sendable {
    let slot: ShortcutSlot
    private(set) var entries: [SwitcherEntry]
    /// The entry that will be chosen; nil when nothing matches the typed text.
    private(set) var mark: EntryID?
    /// The typed text.
    private(set) var filter = ""
    /// The entries whose window or app was asked to go and hasn't yet.
    private(set) var closing: Set<EntryID> = []
    /// The entries that match the typed text, in the list's order.
    private(set) var matches: [SwitcherEntry]

    /// The most characters that can be typed. Longer than any title shown in full.
    static let longestFilter = 64

    init(slot: ShortcutSlot, entries: [SwitcherEntry], mark: EntryID?) {
        self.slot = slot
        self.entries = entries
        self.mark = mark
        matches = entries
    }

    var isFiltering: Bool { !filter.isEmpty }
    var markedEntry: SwitcherEntry? { mark.flatMap(entry) }
    var markedPlace: Int? { matches.firstIndex { $0.id == mark } }

    func entry(_ id: EntryID) -> SwitcherEntry? { entries.first { $0.id == id } }

    // MARK: - Moving the mark

    /// Marks the next or previous entry. At the end it goes on at the other one if it `wraps`,
    /// else it stays.
    mutating func move(forward: Bool, wraps: Bool) {
        guard let place = markedPlace else { return }
        let next = place + (forward ? 1 : -1)
        if matches.indices.contains(next) {
            mark = matches[next].id
        } else if wraps {
            mark = (forward ? matches.first : matches.last)?.id
        }
    }

    /// Marks the entry above or below in a grid with `columns`, without wrapping. Below the end
    /// of a shorter last row is its last entry.
    mutating func moveVertically(down: Bool, columns: Int) {
        guard let place = markedPlace, columns > 0 else { return }
        if !down {
            if place >= columns { mark = matches[place - columns].id }
        } else if place + columns < matches.count {
            mark = matches[place + columns].id
        } else if place / columns < (matches.count - 1) / columns {
            mark = matches.last?.id
        }
    }

    /// Marks the marked app's next or previous window, going round.
    mutating func moveWithinApp(forward: Bool) {
        guard let app = markedEntry?.app.pid else { return }
        let windows = matches.filter { $0.app.pid == app }
        guard let place = windows.firstIndex(where: { $0.id == mark }) else { return }
        mark = windows[(place + (forward ? 1 : windows.count - 1)) % windows.count].id
    }

    /// Marks `id`, if it is among the matches.
    mutating func mark(_ id: EntryID) {
        if matches.contains(where: { $0.id == id }) { mark = id }
    }

    // MARK: - Filtering

    /// Adds `text` to the filter, without control characters and up to ``longestFilter``.
    mutating func type(_ text: String) {
        let room = Self.longestFilter - filter.count
        var added = String(text.filter(Self.isTypeable).prefix(max(room, 0)))
        // A space before the first word would only look as if something were being searched for.
        if filter.isEmpty { added = String(added.drop(while: \.isWhitespace)) }
        guard !added.isEmpty else { return }
        filter += added
        refilter()
    }

    /// Takes the last typed character away.
    mutating func deleteLast() {
        guard isFiltering else { return }
        filter.removeLast()
        if filter.allSatisfy(\.isWhitespace) { filter = "" }
        refilter()
    }

    private static func isTypeable(_ character: Character) -> Bool {
        character.unicodeScalars.allSatisfy { scalar in
            switch scalar.properties.generalCategory {
            // Function and arrow keys "type" private characters.
            case .control, .privateUse, .lineSeparator, .paragraphSeparator, .unassigned: false
            default: true
            }
        }
    }

    /// Whether every word typed is in the entry's title or its app's name.
    static func matches(_ entry: SwitcherEntry, _ filter: String) -> Bool {
        filter.split(whereSeparator: \.isWhitespace).allSatisfy { word in
            [entry.title, entry.app.name].contains { $0.range(of: word, options: SearchText.leniently) != nil }
        }
    }

    /// Finds the matches again. The marked entry stays marked while it matches; otherwise the
    /// first match is.
    private mutating func refilter() {
        matches = isFiltering ? entries.filter { Self.matches($0, filter) } : entries
        if markedPlace == nil { mark = matches.first?.id }
    }

    // MARK: - Changes to the list

    /// Takes the list as it is now: entries keep their places, closed ones go and new ones join
    /// at the end. When the marked one has gone, the mark moves to its neighbour; when it was an
    /// app without a window that has one now, to that window.
    mutating func update(_ current: [SwitcherEntry]) {
        let now = Dictionary(current.map { ($0.id, $0) }) { first, _ in first }
        let known = Set(entries.map(\.id))
        let kept = entries.compactMap { now[$0.id] }
        // At the limit, only an app that isn't there yet still joins.
        var apps = Set(kept.map(\.app.pid))
        var added: [SwitcherEntry] = []
        for entry in current where !known.contains(entry.id) {
            let isNewApp = apps.insert(entry.app.pid).inserted
            if kept.count + added.count < ListBuilder.limit || isNewApp { added.append(entry) }
        }
        let place = markedPlace
        let old = matches
        entries = kept + added
        closing.formIntersection(now.keys)
        matches = isFiltering ? entries.filter { Self.matches($0, filter) } : entries
        guard markedPlace == nil else { return }
        mark = firstWindow(ofMarked: mark) ?? neighbour(of: place, in: old) ?? matches.first?.id
    }

    /// The first window of the app that `mark` stood for.
    private func firstWindow(ofMarked mark: EntryID?) -> EntryID? {
        guard case .app(let pid) = mark else { return nil }
        return matches.first { $0.app.pid == pid }?.id
    }

    /// The nearest entry still there after the one at `place` in `old`, or else before it.
    private func neighbour(of place: Int?, in old: [SwitcherEntry]) -> EntryID? {
        guard let place else { return nil }
        let there = Set(matches.map(\.id))
        return old.dropFirst(place + 1).first { there.contains($0.id) }?.id
            ?? old.prefix(place).last { there.contains($0.id) }?.id
    }

    // MARK: - Closing and quitting

    /// Notes that `ids` were asked to go; they stay listed until they have.
    mutating func beginClosing(_ ids: some Sequence<EntryID>) {
        closing.formUnion(ids.filter { entry($0) != nil })
    }

    /// Notes that `ids` are staying after all.
    mutating func stopClosing(_ ids: some Sequence<EntryID>) {
        closing.subtract(ids)
    }
}
