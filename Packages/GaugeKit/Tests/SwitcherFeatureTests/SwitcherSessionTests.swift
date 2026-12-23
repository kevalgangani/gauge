import CoreGraphics
import Testing

@testable import SwitcherFeature

/// Moving the mark, typing, and lists that change while the switcher is open.
struct SwitcherSessionTests {
    /// An entry for window `id` of the app with process `pid`.
    static func entry(_ id: CGWindowID, app pid: pid_t = 100, _ title: String = "", name: String = "App")
        -> SwitcherEntry
    {
        SwitcherEntry(
            window: ListedWindow(
                id: id, app: RunningApp(pid: pid, bundleID: nil, name: name, isHidden: false), process: pid,
                title: title.isEmpty ? "Window \(id)" : title, frame: .zero))
    }

    private func session(_ entries: [SwitcherEntry], mark: CGWindowID? = nil) -> SwitcherSession {
        SwitcherSession(slot: .apps, entries: entries, mark: mark.map(EntryID.window) ?? entries.first?.id)
    }

    private func session(_ ids: ClosedRange<CGWindowID>, mark: CGWindowID) -> SwitcherSession {
        session(ids.map { Self.entry($0) }, mark: mark)
    }

    // MARK: - Moving

    @Test func aFreshPressWrapsAndAHeldKeyStops() {
        var session = session(1...3, mark: 2)
        session.move(forward: true, wraps: false)
        #expect(session.mark == .window(3))
        session.move(forward: true, wraps: false)
        #expect(session.mark == .window(3))
        session.move(forward: true, wraps: true)
        #expect(session.mark == .window(1))
        session.move(forward: false, wraps: false)
        #expect(session.mark == .window(1))
        session.move(forward: false, wraps: true)
        #expect(session.mark == .window(3))
    }

    /// Eleven entries in columns of four: 1 to 4, 5 to 8, and 9 to 11.
    @Test(arguments: [2: 6, 7: 11, 8: 11, 10: 10, 11: 11])
    func downStaysInItsColumnOrLandsOnTheLastEntry(from: CGWindowID, to: CGWindowID) {
        var session = session(1...11, mark: from)
        session.moveVertically(down: true, columns: 4)
        #expect(session.mark == .window(to))
    }

    @Test(arguments: [11: 7, 5: 1, 3: 3])
    func upStaysInItsColumnWithoutWrapping(from: CGWindowID, to: CGWindowID) {
        var session = session(1...11, mark: from)
        session.moveVertically(down: false, columns: 4)
        #expect(session.mark == .window(to))
    }

    @Test func theKeyOfWindowsGoesRoundTheMarkedAppsWindows() {
        let entries = [
            Self.entry(1, app: 100), Self.entry(2, app: 200), Self.entry(3, app: 100), Self.entry(4, app: 100),
        ]
        var session = session(entries, mark: 3)
        session.moveWithinApp(forward: true)
        #expect(session.mark == .window(4))
        session.moveWithinApp(forward: true)
        #expect(session.mark == .window(1))
        session.moveWithinApp(forward: false)
        #expect(session.mark == .window(4))
        session.mark(.window(2))
        session.moveWithinApp(forward: true)
        #expect(session.mark == .window(2))
    }

    @Test func nothingMovesInAnEmptyList() {
        var session = session([])
        session.move(forward: true, wraps: true)
        session.moveVertically(down: true, columns: 3)
        session.moveWithinApp(forward: true)
        session.mark(.window(9))
        #expect(session.mark == nil)
    }

    // MARK: - Filtering

    private let documents = [
        entry(1, app: 1, "Résumé 2026", name: "Pages"), entry(2, app: 2, "Inbox", name: "Mail"),
        entry(3, app: 1, "Letter to Zoë", name: "Pages"), entry(4, app: 3, "straße", name: "Notes"),
    ]

    @Test(arguments: [
        ("resume", [1]), ("RÉSUMÉ", [1]), ("pages letter", [3]), ("letter   PAGES", [3]), ("a", [1, 2, 3, 4]),
        ("zoe", [3]), ("mail letter", []), ("ｉｎｂｏｘ", [2]), ("2026 r", [1]), ("not a match", []),
    ])
    func everyWordIsInTheTitleOrTheAppsName(typed: String, expected: [CGWindowID]) {
        var session = session(documents)
        for character in typed { session.type(String(character)) }
        #expect(session.matches.map(\.id) == expected.map(EntryID.window))
        #expect(session.entries.count == 4)
    }

    @Test func theMarkSurvivesWhileItMatches() {
        var session = session(documents, mark: 3)
        session.type("pages")
        #expect(session.mark == .window(3))
        session.type(" res")
        #expect(session.mark == .window(1))
        for _ in 0..<4 { session.deleteLast() }
        #expect(session.filter == "pages" && session.mark == .window(1))
        session.type("x")
        #expect(session.mark == nil && session.markedEntry == nil && session.matches.isEmpty)
        session.move(forward: true, wraps: true)
        #expect(session.mark == nil)
        session.deleteLast()
        #expect(session.mark == .window(1))
    }

    @Test func movingStaysWithinTheMatches() {
        var session = session(documents, mark: 1)
        session.type("pages")
        session.move(forward: true, wraps: true)
        #expect(session.mark == .window(3))
        session.move(forward: true, wraps: true)
        #expect(session.mark == .window(1))
    }

    @Test func onlyWhatCanBeSeenIsTypedAndNotWithoutEnd() {
        var session = session(documents)
        session.type("\u{1B}\u{7F}\r\n\t\u{F700}")
        session.type(" ")
        #expect(!session.isFiltering)
        session.type("a\u{8}b c👩‍👩‍👧é")
        #expect(session.filter == "ab c👩‍👩‍👧é")
        for _ in 0..<100 { session.type("long") }
        #expect(session.filter.count == SwitcherSession.longestFilter)
        for _ in 0..<100 { session.deleteLast() }
        #expect(!session.isFiltering && session.matches.count == 4)
    }

    // MARK: - Changes while open

    @Test func newEntriesGoLastAndTheOrderStays() {
        var session = session(1...3, mark: 2)
        session.update([Self.entry(9), Self.entry(3), Self.entry(2, "New title"), Self.entry(1), Self.entry(8)])
        #expect(session.entries.map(\.id) == [1, 2, 3, 9, 8].map(EntryID.window))
        #expect(session.mark == .window(2) && session.markedEntry?.title == "New title")
    }

    @Test func theMarkMovesToANeighbour() {
        var session = session(1...5, mark: 3)
        session.update([1, 2, 5].map { Self.entry($0) })
        #expect(session.mark == .window(5))
        session.update([1, 2].map { Self.entry($0) })
        #expect(session.mark == .window(2))
        session.update([])
        #expect(session.mark == nil && session.entries.isEmpty)
    }

    @Test func aMarkedAppsFirstWindowIsMarked() {
        let app = RunningApp(pid: 7, bundleID: nil, name: "Pages")
        let entries = [Self.entry(1), SwitcherEntry(app: app, hasNoWindow: true), Self.entry(2)]
        var session = session(entries)
        session.mark(.app(7))
        let opened = [Self.entry(8, app: 7), Self.entry(9, app: 7)]
        session.update([Self.entry(1), Self.entry(2)] + opened)
        #expect(session.entries.map(\.id) == [1, 2, 8, 9].map(EntryID.window) && session.mark == .window(8))
        // Another app's doesn't take the mark along.
        session = self.session(entries, mark: 1)
        session.update([Self.entry(1), Self.entry(2)] + opened)
        #expect(session.mark == .window(1))
    }

    @Test func aFilterAppliesToNewEntriesToo() {
        var session = session(documents, mark: 2)
        session.type("letter")
        session.update(documents + [Self.entry(5, "Letters"), Self.entry(6, "Other")])
        #expect(session.matches.map(\.id) == [.window(3), .window(5)])
        #expect(session.mark == .window(3))
    }

    @Test func theLimitHoldsWhileOpenExceptForNewApps() {
        let limit = CGWindowID(ListBuilder.limit)
        var session = session(1...limit, mark: 1)
        let entries = (1...limit).map { Self.entry($0) }
        session.update(entries + [Self.entry(500), Self.entry(501, app: 200), Self.entry(502, app: 200)])
        #expect(session.entries.suffix(2).map(\.id) == [.window(limit), .window(501)])
    }

    @Test func entriesBeingClosedStayUntilTheyAreGone() {
        var session = session(1...3, mark: 1)
        session.beginClosing([.window(1), .window(2), .window(99)])
        #expect(session.closing == [.window(1), .window(2)])
        #expect(session.mark == .window(1) && session.entries.count == 3)
        session.stopClosing([.window(2)])
        session.update([2, 3].map { Self.entry($0) })
        #expect(session.closing.isEmpty && session.mark == .window(2))
    }
}
