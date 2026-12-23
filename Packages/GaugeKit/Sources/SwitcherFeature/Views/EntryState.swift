import GaugeUI
import SwiftUI

/// What state an entry is in, in marks for the eye and words for VoiceOver.
enum EntryState: CaseIterable {
    case noWindow, minimized, fullscreen, hidden, elsewhere

    /// The states `entry` is in.
    static func states(of entry: SwitcherEntry) -> [EntryState] {
        allCases.filter { state in
            switch state {
            case .noWindow: entry.hasNoWindow
            case .minimized: entry.window?.isMinimized == true
            case .fullscreen: entry.window?.isFullscreen == true
            case .hidden: entry.app.isHidden
            // A fullscreen window is always on a Space of its own, which goes without saying.
            case .elsewhere: entry.window.map { $0.isElsewhere && !$0.isFullscreen } ?? false
            }
        }
    }

    /// The states shown as marks: an app with no window already looks different.
    static func marks(of entry: SwitcherEntry) -> [EntryState] { states(of: entry).filter { $0 != .noWindow } }

    /// The mark on an app's icon: that of its only window. That the app is hidden is said by the
    /// window's own mark above the icons.
    static func badge(of group: AppGroup) -> EntryState? {
        guard group.windows.count == 1, let entry = group.windows.first else { return nil }
        return marks(of: entry).first { $0 != .hidden }
    }

    var symbol: String {
        switch self {
        case .noWindow: "macwindow"
        case .minimized: "dock.arrow.down.rectangle"
        case .fullscreen: "arrow.up.left.and.arrow.down.right"
        case .hidden: "eye.slash"
        case .elsewhere: "square.stack.3d.down.right"
        }
    }

    var name: LocalizedStringResource {
        switch self {
        case .noWindow: LocalizedStringResource("no window", bundle: .switcherFeature)
        case .minimized: LocalizedStringResource("minimized", bundle: .switcherFeature)
        case .fullscreen: LocalizedStringResource("fullscreen", bundle: .switcherFeature)
        case .hidden: LocalizedStringResource("hidden", bundle: .switcherFeature)
        case .elsewhere: LocalizedStringResource("on another Space", bundle: .switcherFeature)
        }
    }

    /// An app's number of windows in words.
    static func count(of group: AppGroup) -> LocalizedStringResource {
        switch group.windows.count {
        case 0 where group.entries.contains(where: \.hasNoWindow):
            LocalizedStringResource("No open windows", bundle: .switcherFeature)
        // One that hasn't answered may have some, so nothing is claimed.
        case 0: .verbatim("")
        case 1: LocalizedStringResource("1 window", bundle: .switcherFeature)
        case let count: LocalizedStringResource("\(count) windows", bundle: .switcherFeature)
        }
    }

    // MARK: - For VoiceOver

    /// An entry in words: its title, its app if the title doesn't tell, and its states.
    static func spoken(_ entry: SwitcherEntry) -> String { list(phrases(for: entry)) }

    /// An app's icon in words: the entry it stands for, and how many windows there are.
    static func spoken(_ group: AppGroup, standingFor entry: SwitcherEntry) -> String {
        list(phrases(for: entry) + (group.windows.count > 1 ? [String(localized: count(of: group))] : []))
    }

    private static func phrases(for entry: SwitcherEntry) -> [String] {
        let app = entry.window == nil || entry.titleNamesApp ? [] : [entry.app.name]
        return [entry.title] + app + states(of: entry).map { String(localized: $0.name) }
    }

    /// `phrases` one after the other, separated as the user's language does it.
    private static func list(_ phrases: [String]) -> String {
        phrases.formatted(.list(type: .and, width: .narrow))
    }

    /// The typed text and the number of matches.
    static func filterCount(_ session: SwitcherSession) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(session.matches.count) of \(session.entries.count)", bundle: .switcherFeature)
    }
}
