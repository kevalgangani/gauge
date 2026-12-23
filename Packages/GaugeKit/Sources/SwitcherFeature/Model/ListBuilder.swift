import CoreGraphics
import Foundation

/// The entries a shortcut opens with, and the one that is marked.
struct SwitcherList: Equatable, Sendable {
    var entries: [SwitcherEntry]
    /// Whether the first entry is the front window, or stands for the front app.
    var startsWithFront: Bool

    /// The entry marked at first: the last when starting ``isBackwards``, else the one used
    /// before the front window. When nothing leads for the front app, that is the first entry,
    /// passing over any window the front app has further on, such as one just minimized.
    func firstMark(isBackwards: Bool, frontApp: pid_t?) -> EntryID? {
        if isBackwards { return entries.last?.id }
        if startsWithFront { return (entries.dropFirst().first ?? entries.first)?.id }
        return (entries.first { $0.app.pid != frontApp } ?? entries.first)?.id
    }
}

/// Makes the list out of the windows there are, their use and the settings.
struct ListBuilder {
    /// The most entries listed. A hundred cards already take several screens to look through,
    /// and typing finds a window faster; without a limit, an app that opens windows by the
    /// thousand would stop the switcher from opening at all.
    static let limit = 100

    let survey: WindowSurvey
    let options: ListOptions
    let order: UseOrder
    /// The app in front, and the window its typing goes to if known.
    let frontApp: pid_t?
    let focused: CGWindowID?
    /// Whether ``focused`` was only just chosen. It can still be on its way out of the Dock or from
    /// another Space then.
    var isFocusExpected = false
    /// The display the panel opens on, for ``ListOptions/currentDisplayOnly``.
    let panelDisplay: CGRect?

    /// The list for `slot`. `kept` are the entries an open switcher already has: with one entry
    /// per app, an app keeps the window it is listed with.
    func list(for slot: ShortcutSlot, keeping kept: Set<EntryID> = []) -> SwitcherList {
        let all = survey.windows()
        var windows = sorted(all.filter { isAllowed($0, in: slot) })
        let front = frontWindow(among: windows, zOrder: all)
        if let front { windows.moveToFront { $0.id == front } }
        if slot == .apps, options.oneEntryPerApp { windows = onePerApp(windows, front: front, keeping: kept) }
        var entries = windows.map(SwitcherEntry.init(window:)) + appEntries(for: slot, all: all, listed: windows)
        var startsWithFront = front != nil
        if !startsWithFront, let frontApp, entries.contains(where: { $0.id == .app(frontApp) }) {
            entries.moveToFront { $0.id == .app(frontApp) }
            startsWithFront = true
        }
        if options.minimizedPlacement == .end { entries = puttingMinimizedLast(entries) }
        let list = SwitcherList(entries: entries, startsWithFront: startsWithFront)
        let lead = Set(entries.prefix(1).map(\.id) + [list.firstMark(isBackwards: false, frontApp: frontApp)])
        return SwitcherList(entries: Self.limited(entries, keeping: lead), startsWithFront: startsWithFront)
    }

    // MARK: - Which windows

    private func rule(for app: RunningApp) -> AppRule? { app.bundleID.flatMap { options.appRules[$0] } }

    private func isAllowed(_ window: ListedWindow, in slot: ShortcutSlot) -> Bool {
        if rule(for: window.app) == .never { return false }
        if slot == .windows, window.app.pid != frontApp { return false }
        if window.isFullscreen, !options.showsFullscreen { return false }
        if options.minimizedPlacement == .hidden, countsAsMinimized(window) { return false }
        // A fullscreen window is a Space of its own, so it is listed from every other one.
        if options.currentDesktopOnly, window.isElsewhere, !window.isFullscreen { return false }
        return !options.currentDisplayOnly || isOnPanelDisplay(window)
    }

    private func countsAsMinimized(_ window: ListedWindow) -> Bool {
        window.isMinimized || (window.app.isHidden && options.hiddenAppsLikeMinimized)
    }

    /// Whether the panel's display holds most of `window`. One that is on no display, as a
    /// minimized window may be, belongs to the nearest; one of unknown place belongs to all.
    private func isOnPanelDisplay(_ window: ListedWindow) -> Bool {
        guard let panelDisplay, let frame = window.frame else { return true }
        return Self.display(holding: frame, among: survey.displays) == panelDisplay
    }

    /// The display of `displays` with most of `frame` on it, or else the nearest.
    static func display(holding frame: CGRect, among displays: [CGRect]) -> CGRect? {
        func shared(_ display: CGRect) -> CGFloat {
            let part = display.intersection(frame)
            return part.isNull ? 0 : part.width * part.height
        }
        func distance(_ display: CGRect) -> CGFloat {
            hypot(display.midX - frame.midX, display.midY - frame.midY)
        }
        guard let most = displays.max(by: { shared($0) < shared($1) }), shared(most) > 0 else {
            return displays.min { distance($0) < distance($1) }
        }
        return most
    }

    // MARK: - Their order

    /// By last use; then, of those not used since the switcher started, the ones in view from
    /// front to back; then the rest by how recently their app was used.
    private func sorted(_ windows: [ListedWindow]) -> [ListedWindow] {
        let used = Self.places(order.windows)
        let apps = Self.places(order.apps)
        func rank(_ item: (offset: Int, element: ListedWindow)) -> [Int] {
            if let place = used[item.element.id] { return [0, place, 0] }
            if item.element.isInView { return [1, item.offset, 0] }
            return [2, apps[item.element.app.pid] ?? .max, item.offset]
        }
        return windows.enumerated().map { (rank: rank($0), window: $0.element) }
            .sorted { $0.rank.lexicographicallyPrecedes($1.rank) }.map(\.window)
    }

    private static func places<Item: Hashable>(_ items: [Item]) -> [Item: Int] {
        Dictionary(items.enumerated().map { ($1, $0) }) { first, _ in first }
    }

    /// The front window: the one with focus, or when that isn't known or listed, the frontmost
    /// of the front app's visible ones.
    private func frontWindow(among windows: [ListedWindow], zOrder: [ListedWindow]) -> CGWindowID? {
        if isFocusExpected, windows.contains(where: { $0.id == focused }) { return focused }
        let ofFrontApp = Set(windows.lazy.filter { $0.app.pid == frontApp && $0.isInView }.map(\.id))
        if let focused, ofFrontApp.contains(focused) { return focused }
        return zOrder.first { ofFrontApp.contains($0.id) }?.id
    }

    /// Each app's latest window, or its latest in view if there is one.
    private func onePerApp(
        _ windows: [ListedWindow], front: CGWindowID?, keeping kept: Set<EntryID>
    ) -> [ListedWindow] {
        let chosen = Dictionary(grouping: windows, by: \.app.pid).values.compactMap { windows in
            windows.first { kept.contains(.window($0.id)) } ?? windows.first { $0.id == front }
                ?? windows.first(where: \.isInView) ?? windows.first
        }
        let ids = Set(chosen.map(\.id))
        return windows.filter { ids.contains($0.id) }
    }

    private func puttingMinimizedLast(_ entries: [SwitcherEntry]) -> [SwitcherEntry] {
        let isLast = { (entry: SwitcherEntry) in entry.window.map(countsAsMinimized) ?? false }
        return entries.filter { !isLast($0) } + entries.filter(isLast)
    }

    // MARK: - Apps listed for themselves

    /// The entries for apps of which no window is listed, by last use.
    private func appEntries(for slot: ShortcutSlot, all: [ListedWindow], listed: [ListedWindow]) -> [SwitcherEntry] {
        guard slot != .allWindows else { return [] }
        let apps = Self.places(order.apps)
        let withListed = Set(listed.map(\.app.pid))
        let candidates = survey.apps.filter {
            !withListed.contains($0.pid) && isListedForItself($0, in: slot, all: all)
        }
        return candidates.enumerated()
            .sorted { (apps[$0.element.pid] ?? .max, $0.offset) < (apps[$1.element.pid] ?? .max, $1.offset) }
            .map { SwitcherEntry(app: $0.element, hasNoWindow: survey.hasNoWindow($0.element, among: all)) }
    }

    private func isListedForItself(_ app: RunningApp, in slot: ShortcutSlot, all: [ListedWindow]) -> Bool {
        let rule = rule(for: app)
        if rule == .never { return false }
        // The front app is always there to be seen, even when none of its windows is listed.
        if slot == .windows { return app.pid == frontApp }
        if options.currentDisplayOnly { return false }
        let windows = all.filter { $0.app.pid == app.pid }
        if !windows.isEmpty, !isUnreachable(windows) { return false }
        switch rule {
        case .showWithoutWindows: return true
        case .windowsOnly, .never: return false
        case nil: break
        }
        switch options.windowlessApps {
        case .none: return false
        case .finder: return app.isFinder
        case .all: return true
        }
    }

    /// Whether an app with only `windows`, none of them listed, could not be switched to at all.
    /// It matters while macOS's own ⌘Tab is replaced and minimized, hidden or fullscreen windows
    /// are left out. Windows left out for being on another Space don't count: showing only
    /// what is on this one is what that setting is for.
    private func isUnreachable(_ windows: [ListedWindow]) -> Bool {
        options.keepsEveryAppReachable
            && !windows.contains { options.currentDesktopOnly && $0.isElsewhere && !$0.isFullscreen }
    }

    // MARK: - The limit

    /// `entries` without the last ones past ``limit``. Those in `lead`, and an app's only entry,
    /// always stay, so with more apps than the limit the list is longer.
    static func limited(_ entries: [SwitcherEntry], keeping lead: Set<EntryID?>) -> [SwitcherEntry] {
        var excess = entries.count - limit
        guard excess > 0 else { return entries }
        var perApp = entries.reduce(into: [:]) { $0[$1.app.pid, default: 0] += 1 }
        var dropped: Set<EntryID> = []
        for entry in entries.reversed()
        where excess > 0 && !lead.contains(entry.id) && perApp[entry.app.pid, default: 0] > 1 {
            perApp[entry.app.pid, default: 0] -= 1
            dropped.insert(entry.id)
            excess -= 1
        }
        return entries.filter { !dropped.contains($0.id) }
    }
}

extension Array {
    /// Moves the first element that matches to the front; the others keep their order.
    fileprivate mutating func moveToFront(where matches: (Element) -> Bool) {
        guard let place = firstIndex(where: matches) else { return }
        insert(remove(at: place), at: 0)
    }
}
