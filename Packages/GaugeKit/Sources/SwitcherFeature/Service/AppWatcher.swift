import CoreGraphics
import Foundation

/// Keeps what one app says about its windows up to date, so opening the switcher needs no
/// answer from it.
///
/// The app announces changes; only what an announcement is about is asked again. An app that
/// doesn't answer, because it is still starting up or hangs, is asked again after longer and
/// longer pauses, and at once when something suggests it is ready.
@MainActor
final class AppWatcher {
    /// The pauses before asking an app that didn't answer again. Most apps need well under a
    /// second to start up; at the longest pause, one that hangs for hours costs nothing.
    static let firstPause: Duration = .milliseconds(250)
    static let longestPause: Duration = .seconds(30)

    let pid: pid_t
    let probe: any AppProbing
    private(set) var report = AppReport()

    /// Called when ``report`` changed in a way that can change the list.
    var onChange: (() -> Void)?
    /// Called when the app says which window has focus.
    var onFocus: ((CGWindowID?) -> Void)?
    /// Called when a window has closed.
    var onClose: ((CGWindowID) -> Void)?
    /// Whether the user has hidden the app.
    var isAppHidden: () -> Bool = { false }

    /// Windows renamed since their title was last read. A terminal can rename its window many
    /// times a second, so nothing is asked until the switcher opens and the title matters.
    private(set) var renamed: Set<CGWindowID> = []
    private var attaching: Task<Void, Never>?
    private var isScanning = false
    private var isAskingFocus = false
    private var focusChangedMeanwhile = false
    private let pause: @Sendable (Duration) async throws -> Void

    init(
        pid: pid_t, probe: any AppProbing,
        pause: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
    ) {
        self.pid = pid
        self.probe = probe
        self.pause = pause
    }

    // MARK: - Starting and stopping

    func start() {
        Self.watchers[pid] = self
        attach()
    }

    func stop() {
        attaching?.cancel()
        attaching = nil
        if Self.watchers[pid] === self { Self.watchers[pid] = nil }
        onChange = nil
        onFocus = nil
        onClose = nil
        Task { [probe] in await probe.detach() }
    }

    /// Asks an app that hasn't answered yet again now, or one that has what windows it has now.
    func lookAgain() {
        if report.hasAnswered { scan() } else { attach() }
    }

    private func attach() {
        attaching?.cancel()
        attaching = Task { [weak self, probe, pause] in
            var wait = Self.firstPause
            while !Task.isCancelled {
                if let scan = await probe.attach() {
                    if !Task.isCancelled { self?.take(scan) }
                    return
                }
                do { try await pause(wait) } catch { return }
                wait = min(wait * 2, Self.longestPause)
            }
        }
    }

    private func scan() {
        guard !isScanning else { return }
        isScanning = true
        Task { [weak self, probe] in
            let scan = await probe.scan()
            guard let self else { return }
            isScanning = false
            if let scan { take(scan) }
        }
    }

    // MARK: - Announcements

    private static var watchers: [pid_t: AppWatcher] = [:]

    /// Passes an app's announcement to whoever watches it.
    static func deliver(_ event: AppEvent, from pid: pid_t) {
        watchers[pid]?.handle(event)
    }

    func handle(_ event: AppEvent) {
        switch event {
        case .focusChanged: askFocus()
        case .windowOpened(let element), .windowMinimized(let element):
            Task { [weak self, probe] in
                if let facts = await probe.adopt(element) { self?.merge([facts]) }
            }
        case .windowClosed(let window): close(window)
        case .windowRenamed(let window): renamed.insert(window)
        }
    }

    /// Asks which window has focus. The announcement isn't relied on for that: it can name a
    /// window that isn't focused. Announcements that come while the app is answering are
    /// covered by one more question at the end.
    func askFocus() {
        guard !isAskingFocus else {
            focusChangedMeanwhile = true
            return
        }
        isAskingFocus = true
        Task { [weak self, probe] in
            let answer = await probe.focus()
            guard let self else { return }
            isAskingFocus = false
            if focusChangedMeanwhile {
                focusChangedMeanwhile = false
                askFocus()
            } else {
                if let answer { merge(answer.windows) }
                // Without an answer, it is no longer known.
                report.focused = answer?.focused
                onFocus?(answer?.focused)
            }
        }
    }

    /// Reads the titles that changed since they were last read.
    func refreshTitles() {
        guard !renamed.isEmpty else { return }
        let windows = renamed
        renamed = []
        Task { [weak self, probe] in
            var facts: [WindowFacts] = []
            for window in windows { if let read = await probe.facts(of: window) { facts.append(read) } }
            self?.merge(facts)
        }
    }

    private func close(_ window: CGWindowID) {
        renamed.remove(window)
        Task { [probe] in await probe.forget(window) }
        guard report.windows.removeValue(forKey: window) != nil else { return }
        onClose?(window)
        onChange?()
    }

    // MARK: - Answers

    /// Takes what the app says of its windows. Those it doesn't mention are kept: they may be on
    /// another Space, and ones that closed are announced.
    private func take(_ scan: AppScan) {
        let isFirst = !report.hasAnswered
        report.hasAnswered = true
        report.focused = scan.focused
        merge(scan.windows, isNews: isFirst)
        onFocus?(scan.focused)
    }

    private func merge(_ windows: [WindowFacts], isNews: Bool = false) {
        var isNews = isNews
        for facts in windows {
            let earlier = report.windows[facts.id]
            let facts = facts.keepingKind(of: earlier, appIsHidden: isAppHidden())
            if facts != earlier { isNews = true }
            report.windows[facts.id] = facts
            renamed.remove(facts.id)
        }
        if isNews { onChange?() }
    }
}
