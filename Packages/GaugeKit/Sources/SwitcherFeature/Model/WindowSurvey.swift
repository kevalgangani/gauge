import CoreGraphics
import Foundation

/// A window to list, with the app it belongs to.
struct ListedWindow: Equatable, Sendable {
    let id: CGWindowID
    let app: RunningApp
    /// The process that has the window: the app itself, or a helper inside its bundle.
    let process: pid_t
    /// Its title, or its app's name when it has none.
    var title: String
    /// Where it is, or was before it was minimized, with the origin at the top left of the first
    /// display. Nil when unknown.
    var frame: CGRect?
    var isMinimized = false
    var isFullscreen = false
    /// Whether it is on a Space that isn't showing.
    var isElsewhere = false

    /// Whether it can be seen now, though perhaps behind other windows.
    var isInView: Bool { !isMinimized && !app.isHidden && !isElsewhere }
}

/// Everything known about apps and windows at one moment, and the windows it amounts to.
struct WindowSurvey {
    /// macOS's own list, front to back.
    var surfaces: [Surface] = []
    /// The apps with a Dock icon, and Gauge while it has a window.
    var apps: [RunningApp] = []
    /// The app that each helper process with surfaces works for.
    var owners: [pid_t: pid_t] = [:]
    /// What each process has said about its windows.
    var reports: [pid_t: AppReport] = [:]
    /// A window's Spaces; nil when macOS can't tell.
    var spaces: (CGWindowID) -> [UInt64]? = { _ in nil }
    var topology: SpaceTopology?
    /// The displays, with the origin at the top left of the first one.
    var displays: [CGRect] = []
    var namesAreReadable = true

    /// The windows to list, front to back, and then those that macOS's list leaves out.
    func windows() -> [ListedWindow] {
        let apps = Dictionary(self.apps.map { ($0.pid, $0) }) { first, _ in first }
        let judge = WindowJudge(displays: displays, namesAreReadable: namesAreReadable)
        let onScreen = Set(surfaces.lazy.filter(\.isOnScreen).map(\.id))
        let describing = Set(
            reports.filter { report in report.value.windows.keys.contains(where: onScreen.contains) }.keys)
        var listed = surfaces.compactMap { surface -> ListedWindow? in
            guard let app = apps[surface.pid] ?? owners[surface.pid].flatMap({ apps[$0] }) else { return nil }
            var evidence = WindowJudge.Evidence(surface: surface, app: app)
            evidence.facts = reports[surface.pid]?.windows[surface.id]
            evidence.appHasAnswered = reports[surface.pid]?.hasAnswered ?? false
            evidence.appShowsOtherWindows = describing.contains(surface.pid)
            return window(evidence, id: surface.id, process: surface.pid, judge: judge)
        }
        let known = Set(surfaces.map(\.id))
        for (process, report) in reports.sorted(by: { $0.key < $1.key }) {
            guard let app = apps[process] ?? owners[process].flatMap({ apps[$0] }) else { continue }
            for facts in report.windows.values.sorted(by: { $0.id < $1.id }) where !known.contains(facts.id) {
                let evidence = WindowJudge.Evidence(facts: facts, app: app)
                if let window = window(evidence, id: facts.id, process: process, judge: judge) { listed.append(window) }
            }
        }
        return listed
    }

    /// Whether `app` is known to have no window at all, not just none that could be found.
    func hasNoWindow(_ app: RunningApp, among windows: [ListedWindow]) -> Bool {
        reports[app.pid]?.hasAnswered == true && !windows.contains { $0.app.pid == app.pid }
    }

    private func window(
        _ evidence: WindowJudge.Evidence, id: CGWindowID, process: pid_t, judge: WindowJudge
    ) -> ListedWindow? {
        guard judge.isWorthAskingAbout(evidence) else { return nil }
        var evidence = evidence
        evidence.spaces = spaces(id)
        if let topology, let spaces = evidence.spaces {
            evidence.isOnVisibleSpace = !topology.visible.isDisjoint(with: spaces)
            evidence.isOnFullscreenSpace = !topology.fullscreen.isDisjoint(with: spaces)
        } else {
            evidence.isOnVisibleSpace = evidence.surface?.isOnScreen ?? true
        }
        guard judge.isWindow(evidence) else { return nil }
        let isOffScreen = evidence.surface?.isOnScreen == false
        let title = [evidence.facts?.title, evidence.surface?.name].lazy.compactMap { $0 }.first { title in
            title.contains { !$0.isWhitespace }
        }
        return ListedWindow(
            id: id, app: evidence.app, process: process, title: title ?? evidence.app.name,
            frame: evidence.surface?.frame ?? evidence.facts?.frame,
            // An app too busy to say: on a Space that shows, but not to be seen.
            isMinimized: evidence.facts?.isMinimized
                ?? (isOffScreen && evidence.isOnVisibleSpace && !evidence.app.isHidden),
            isFullscreen: evidence.facts?.isFullscreen ?? evidence.isOnFullscreenSpace,
            isElsewhere: !evidence.isOnVisibleSpace)
    }
}
