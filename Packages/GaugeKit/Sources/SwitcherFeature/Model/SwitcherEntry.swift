import CoreGraphics
import Foundation

/// What an entry is of, which stays the same while it is listed.
enum EntryID: Hashable, Sendable {
    case window(CGWindowID)
    case app(pid_t)
}

/// One thing to switch to: a window, or an app listed for itself.
struct SwitcherEntry: Identifiable, Equatable, Sendable {
    let app: RunningApp
    /// Nil when the entry stands for the app itself.
    let window: ListedWindow?
    /// Whether the app is known to have no window. Not so for an app that hasn't answered yet, or
    /// whose windows the settings leave out.
    let hasNoWindow: Bool

    init(window: ListedWindow) {
        app = window.app
        self.window = window
        hasNoWindow = false
    }

    init(app: RunningApp, hasNoWindow: Bool) {
        self.app = app
        window = nil
        self.hasNoWindow = hasNoWindow
    }

    var id: EntryID { window.map { .window($0.id) } ?? .app(app.pid) }
    var title: String { window?.title ?? app.name }

    /// Whether the title already tells which app it is, so its name needn't be shown as well.
    var titleNamesApp: Bool { SearchText.isWord(app.name, in: title) }
}

/// How typed text is compared: whatever the case, the accents and the width of the characters.
enum SearchText {
    static let leniently: String.CompareOptions = [.caseInsensitive, .diacriticInsensitive, .widthInsensitive]

    /// Whether `word`, which can be several, is in `text` by itself: “Arc” is in “Arc – News”, but
    /// not in “Search”.
    static func isWord(_ word: String, in text: String) -> Bool {
        var rest = text[...]
        while let found = rest.range(of: word, options: leniently) {
            let neighbours = [text[..<found.lowerBound].last, text[found.upperBound...].first]
            if !neighbours.contains(where: { $0?.isLetter == true || $0?.isNumber == true }) { return true }
            rest = rest[found.upperBound...]
        }
        return false
    }
}

/// The entries of one app, for the layouts that show an icon per app.
struct AppGroup: Identifiable, Equatable, Sendable {
    let app: RunningApp
    /// In the list's order, so the first is the app's most recently used window.
    var entries: [SwitcherEntry]

    var id: pid_t { app.pid }
    var windows: [SwitcherEntry] { entries.filter { $0.window != nil } }
    var hasWindow: Bool { entries.contains { $0.window != nil } }

    /// `entries` by app, each where its first entry is, with apps that have no window last.
    static func groups(of entries: [SwitcherEntry]) -> [AppGroup] {
        var groups: [AppGroup] = []
        var places: [pid_t: Int] = [:]
        for entry in entries {
            if let place = places[entry.app.pid] {
                groups[place].entries.append(entry)
            } else {
                places[entry.app.pid] = groups.count
                groups.append(AppGroup(app: entry.app, entries: [entry]))
            }
        }
        return groups.filter(\.hasWindow) + groups.filter { !$0.hasWindow }
    }
}
