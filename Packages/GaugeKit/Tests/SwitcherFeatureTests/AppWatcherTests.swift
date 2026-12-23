import AppKit
import Testing

@testable import SwitcherFeature

/// An app that answers as the test tells it to, and counts what it is asked.
private actor FakeApp: AppProbing {
    private var scans: [AppScan?]
    private var focused: AppScan?
    private var facts: [CGWindowID: WindowFacts] = [:]
    private(set) var questions: [String: Int] = [:]

    init(attach scans: [AppScan?], focus: AppScan? = nil) {
        self.scans = scans
        focused = focus
    }

    func set(_ facts: WindowFacts) { self.facts[facts.id] = facts }
    func setFocus(_ focus: AppScan?) { focused = focus }
    func setScan(_ scan: AppScan?) { scans = [scan] }

    private func answer(_ question: String) { questions[question, default: 0] += 1 }

    func attach() -> AppScan? {
        answer("attach")
        return scans.count > 1 ? scans.removeFirst() : scans.first ?? nil
    }
    func scan() -> AppScan? {
        answer("scan")
        return scans.first ?? nil
    }
    func focus() -> AppScan? {
        answer("focus")
        return focused
    }
    func adopt(_ window: AccessibilityElement) -> WindowFacts? { nil }
    func facts(of window: CGWindowID) -> WindowFacts? {
        answer("facts")
        return facts[window]
    }
    func forget(_ window: CGWindowID) { answer("forget") }
    func detach() { answer("detach") }
}

@MainActor
struct AppWatcherTests {
    private func window(_ id: CGWindowID, _ title: String = "") -> WindowFacts {
        WindowFacts(id: id, kind: .standard, title: title)
    }

    /// Lets everything under way finish, or as much of it as `condition` asks for.
    private func wait(until condition: () async -> Bool) async {
        for _ in 0..<2000 {
            if await condition() { return }
            await Task.yield()
        }
        Issue.record("It never happened")
    }

    /// Watchers are found by process, and tests run side by side.
    private static var lastPid: pid_t = 0

    private func watcher(_ app: FakeApp, pauses: @escaping @Sendable (Duration) -> Void = { _ in }) -> AppWatcher {
        Self.lastPid += 1
        return AppWatcher(pid: Self.lastPid, probe: app) { duration in
            pauses(duration)
            try Task.checkCancellation()
            await Task.yield()
        }
    }

    @Test func anAppSlowToStartIsAskedAgainUntilItAnswers() async {
        let app = FakeApp(attach: [nil, nil, nil, AppScan(windows: [window(1)], focused: 1)])
        let (pauses, pause) = AsyncStream.makeStream(of: Duration.self)
        let watcher = watcher(app) { pause.yield($0) }
        var changes = 0
        watcher.onChange = { changes += 1 }
        #expect(!watcher.report.hasAnswered)
        watcher.start()
        await wait { watcher.report.hasAnswered }
        #expect(Array(watcher.report.windows.keys) == [1] && watcher.report.focused == 1 && changes == 1)
        pause.finish()
        var seen: [Duration] = []
        for await duration in pauses { seen.append(duration) }
        #expect(seen == [AppWatcher.firstPause, AppWatcher.firstPause * 2, AppWatcher.firstPause * 4])
        watcher.stop()
    }

    @Test func anAppThatAnsweredWithoutWindowsIsNotTakenForBusy() async {
        let watcher = watcher(FakeApp(attach: [AppScan()]))
        var changes = 0
        watcher.onChange = { changes += 1 }
        watcher.start()
        await wait { watcher.report.hasAnswered }
        #expect(watcher.report.windows.isEmpty && changes == 1)
        watcher.stop()
    }

    @Test func focusIsAskedForAndNotTakenFromTheAnnouncement() async {
        let app = FakeApp(attach: [AppScan(windows: [window(1), window(2)], focused: 1)])
        let watcher = watcher(app)
        var focus: [CGWindowID?] = []
        watcher.onFocus = { focus.append($0) }
        watcher.start()
        await wait { focus == [1] }
        await app.setFocus(AppScan(windows: [window(2)], focused: 2))
        // Announced many times while it answers once: asked once more, not once each.
        for _ in 0..<20 { watcher.handle(.focusChanged) }
        await wait { focus == [1, 2] }
        #expect(await app.questions["focus"] == 2)
        await app.setFocus(nil)
        watcher.handle(.focusChanged)
        await wait { focus.count == 3 }
        #expect(focus.last == .some(nil) && watcher.report.focused == nil)
        watcher.stop()
    }

    @Test func renamingCostsNothingUntilTheTitleIsWanted() async {
        let app = FakeApp(attach: [AppScan(windows: [window(1, "Old"), window(2, "Same")])])
        await app.set(window(1, "New"))
        let watcher = watcher(app)
        watcher.start()
        await wait { watcher.report.hasAnswered }
        let before = await app.questions
        var changes = 0
        watcher.onChange = { changes += 1 }
        for _ in 0..<1000 { AppWatcher.deliver(.windowRenamed(1), from: watcher.pid) }
        for _ in 0..<50 { await Task.yield() }
        #expect(await app.questions == before)
        #expect(changes == 0 && watcher.report.windows[1]?.title == "Old")
        watcher.refreshTitles()
        await wait { watcher.report.windows[1]?.title == "New" }
        #expect(await app.questions["facts"] == 1)
        #expect(changes == 1 && watcher.renamed.isEmpty)
        watcher.stop()
    }

    @Test func aClosedWindowIsForgottenAndOneNotMentionedIsKept() async {
        let app = FakeApp(attach: [AppScan(windows: [window(1), window(2)])])
        let watcher = watcher(app)
        var closed: [CGWindowID] = []
        watcher.onClose = { closed.append($0) }
        watcher.start()
        await wait { watcher.report.hasAnswered }
        // On another Space now, so the app says nothing about 2.
        await app.setScan(AppScan(windows: [window(1), window(3)]))
        watcher.lookAgain()
        await wait { watcher.report.windows[3] != nil }
        #expect(Set(watcher.report.windows.keys) == [1, 2, 3])
        watcher.handle(.windowClosed(2))
        watcher.handle(.windowClosed(2))
        #expect(Set(watcher.report.windows.keys) == [1, 3] && closed == [2])
        watcher.stop()
    }

    @Test func aWatcherThatStoppedHearsNothing() async {
        let app = FakeApp(attach: [AppScan(windows: [window(1)])])
        let watcher = watcher(app)
        watcher.start()
        await wait { watcher.report.hasAnswered }
        watcher.stop()
        AppWatcher.deliver(.windowClosed(1), from: watcher.pid)
        #expect(watcher.report.windows[1] != nil)
        await wait { await app.questions["detach"] == 1 }
    }
}
