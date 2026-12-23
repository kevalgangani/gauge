import AppKit
import Testing

@testable import SwitcherFeature

/// Windows made up for a test.
@MainActor
private final class FakeWindows: WindowSource {
    var desktop = MadeUpDesktop()
    var frontApp: pid_t? = 1
    var focusedWindow: CGWindowID? = 10
    var isFocusExpected = false
    var order = UseOrder()
    var chosen: [CGWindowID] = []

    func currentOrder() -> UseOrder { order }
    func survey() -> WindowSurvey { desktop.survey }
    func catchUp(with surfaces: [Surface]) {}
    func chose(_ window: ListedWindow) { chosen.append(window.id) }

    func use(_ windows: [CGWindowID]) {
        for window in windows.reversed() { order.use(window: window) }
    }
}

/// A panel that is only noted to be there.
@MainActor
private final class FakePanel: PanelShowing {
    var onAction: ((PanelAction) -> Void)?
    var model: PanelModel?
    var display: CGRect?
    var shows = 0

    func show(_ model: PanelModel, on display: CGRect, ignoresHover: Bool) {
        self.model = model
        self.display = display
        shows += 1
    }
    func refresh() {}
    func hide() { model = nil }
}

private struct NoPictures: PictureTaking {
    func isAllowed() async -> Bool { false }
    func picture(of window: CGWindowID, longestSide: Int) async -> TakenPicture {
        TakenPicture(image: nil, time: .zero)
    }
}

/// What the switcher did besides.
@MainActor
private final class Notes {
    var beeps = 0
    var spoken: [String] = []
    /// Lets the wait before the panel end.
    var waits: [CheckedContinuation<Void, any Error>] = []
    var reducesMotion = false
}

/// From the press of a shortcut to the window that comes forward.
@MainActor
struct SwitcherControllerTests {
    private let store = TestDefaults()
    private let settings: SwitcherSettings
    private let windows = FakeWindows()
    private let panel = FakePanel()
    private let keys = FakeKeys()
    private let desk = FakeWindowDesk()
    private let notes = Notes()
    private let closer: WindowCloser
    private let controller: SwitcherController

    init() throws {
        // As on a Mac whose user switched the old "without animation" on.
        store.defaults.set(true, forKey: "switcher.instantSelection")
        settings = SwitcherSettings(defaults: store.defaults)
        settings.appearanceDelay = 0
        closer = WindowCloser(desk: desk)
        var parts = SwitcherController.Parts(
            windows: windows, keys: keys, panel: panel, pictures: WindowPictures(taker: NoPictures()),
            activator: WindowActivator(desk: desk, traveller: SpaceTraveller(desk: desk)) { [desk] in desk.now },
            closer: closer)
        parts.beep = { [notes] in notes.beeps += 1 }
        parts.speak = { [notes] in notes.spoken.append($0) }
        parts.reducesMotion = { [notes] in notes.reducesMotion }
        parts.pause = { [notes] _ in try await withCheckedThrowingContinuation { notes.waits.append($0) } }
        controller = SwitcherController(settings: settings, parts: parts)
        let layout = try TestLayout.named("US")
        controller.sessionKeys = SessionKeys(
            table: ShortcutTable(settings.activeShortcuts, backtickKeys: [50]),
            layout: layout)

        windows.desktop.app("Editor", 1)
        windows.desktop.app("Mail", 2)
        windows.desktop.window(10, of: 1, "Notes")
        windows.desktop.window(11, of: 1, "Report")
        windows.desktop.window(20, of: 2, "Inbox")
        windows.use([10, 20, 11])
    }

    private func open(_ slot: ShortcutSlot = .apps, isBackwards: Bool = false, _ number: Int = 1) {
        controller.handle(.open(.init(slot: slot, isBackwards: isBackwards), session: number))
    }

    private func press(_ key: UInt16, _ modifiers: KeyModifiers = .command, isRepeat: Bool = false) {
        controller.handle(.press(KeyPress(keyCode: key, modifiers: modifiers, isRepeat: isRepeat), session: 1))
    }

    private var listed: [Int] { controller.session?.entries.map(\.number) ?? [] }
    private var mark: Int? { controller.session?.markedEntry?.number }

    // MARK: - Opening and choosing

    @Test func aTapGoesToTheWindowUsedBefore() async {
        open()
        #expect(listed == [10, 20, 11] && mark == 20 && panel.shows == 1)
        controller.handle(.letGo(session: 1))
        #expect(windows.chosen == [20] && desk.done == ["focus 20"])
        #expect(controller.session == nil && panel.model == nil)
    }

    @Test func aTapShorterThanTheWaitShowsNoPanel() async throws {
        settings.appearanceDelay = 200
        open()
        while notes.waits.isEmpty { await Task.yield() }
        // Keys pressed meanwhile count, down included, which goes by the grid that would show.
        press(KeyCode.tab)
        press(KeyCode.leftArrow)
        press(KeyCode.downArrow)
        controller.handle(.letGo(session: 1))
        notes.waits[0].resume()
        for _ in 0..<20 { await Task.yield() }
        #expect(panel.shows == 0 && desk.done == ["focus 20"] && notes.spoken.isEmpty)
    }

    @Test func thePanelShowsAfterTheWait() async throws {
        settings.appearanceDelay = 200
        open()
        press(KeyCode.tab)
        while notes.waits.isEmpty { await Task.yield() }
        #expect(panel.shows == 0)
        notes.waits[0].resume()
        while panel.shows == 0 { await Task.yield() }
        #expect(panel.model?.session.markedEntry?.number == 11)
    }

    @Test func withNothingToListItBeeps() {
        windows.desktop = MadeUpDesktop()
        open()
        #expect(notes.beeps == 1 && panel.shows == 0 && controller.session == nil)
        #expect(keys.state.withLock(\.closed) == [1])
    }

    @Test func escapeChangesNothing() {
        open()
        press(KeyCode.escape)
        #expect(controller.session == nil && windows.chosen.isEmpty && desk.done.isEmpty && panel.model == nil)
        #expect(keys.state.withLock(\.closed) == [1])
        // The modifiers are let go of only now.
        controller.handle(.letGo(session: 1))
        #expect(desk.done.isEmpty)
    }

    @Test func whatArrivesForAnEarlierSessionIsIgnored() {
        open()
        open(.apps, 2)
        controller.handle(.letGo(session: 1))
        controller.handle(.press(KeyPress(keyCode: KeyCode.escape, modifiers: .command), session: 1))
        controller.handle(.scroll(forward: true, session: 1))
        #expect(mark == 20 && desk.done.isEmpty)
    }

    @Test func theWindowsShortcutKeepsToTheFrontApp() {
        open(.windows, isBackwards: true)
        #expect(listed == [10, 11] && mark == 11)
    }

    @Test func theFrontWindowChosenAgainStaysAsItIs() {
        open()
        press(KeyCode.leftArrow)
        #expect(mark == 10)
        controller.handle(.letGo(session: 1))
        #expect(desk.done.isEmpty)
    }

    /// 20 was chosen a moment ago, and its app hasn't said anything yet.
    @Test func whileAWindowIsExpectedChoosingItAgainBringsItForward() {
        windows.frontApp = 2
        windows.focusedWindow = 20
        windows.isFocusExpected = true
        desk.frontProcess = 2
        windows.use([20, 10])
        open()
        #expect(listed.prefix(2) == [20, 10] && mark == 10)
        press(KeyCode.leftArrow)
        controller.handle(.letGo(session: 1))
        #expect(desk.done == ["focus 20"])
    }

    // MARK: - The display

    @Test func itOpensOnTheDisplayOfTheWindowInUse() {
        windows.desktop = MadeUpDesktop(displays: 2)
        windows.desktop.app("Editor", 1)
        windows.desktop.window(10, of: 1, frame: CGRect(x: 1700, y: 100, width: 600, height: 400), space: 10)
        windows.desktop.window(11, of: 1)
        settings.placement = .activeWindow
        settings.currentDisplayOnly = true
        open()
        #expect(panel.display == MadeUpDesktop.right && listed == [10])
        controller.close()
        settings.placement = .menuBar
        open()
        #expect(panel.display == MadeUpDesktop.left && listed == [11])
    }

    // MARK: - While it is open

    @Test func keysMoveTheMarkAndFilter() {
        open()
        press(KeyCode.tab)
        press(KeyCode.tab)
        #expect(mark == 10)
        press(KeyCode.tab, [.command, .shift], isRepeat: true)
        #expect(mark == 10)
        controller.handle(.scroll(forward: true, session: 1))
        #expect(mark == 20)
        // "re", which only "Report" has.
        press(15)
        press(14)
        #expect(controller.session?.filter == "re" && mark == 11)
        #expect(panel.model?.session == controller.session)
        press(KeyCode.returnKey)
        #expect(desk.done == ["focus 11"])
    }

    @Test(arguments: [SwitcherLayout.icons, .simple])
    func upAndDownStepThroughARow(layout: SwitcherLayout) {
        settings.layout = layout
        open()
        let marks = [KeyCode.downArrow, KeyCode.downArrow, KeyCode.upArrow, KeyCode.upArrow, KeyCode.upArrow].map {
            press($0)
            return mark
        }
        // From 20, and staying where they are at either end.
        #expect(listed == [10, 20, 11] && marks == [11, 11, 20, 10, 10])
    }

    @Test func upAndDownGoToTheRowsOfAGrid() {
        settings.maximumColumns = 2
        open(isBackwards: true)
        #expect(mark == 11 && panel.model?.plan.columns == 2)
        let marks = [KeyCode.downArrow, KeyCode.upArrow, KeyCode.upArrow, KeyCode.downArrow].map {
            press($0)
            return mark
        }
        #expect(listed == [10, 20, 11] && marks == [11, 10, 10, 11])
        // Nothing is below the second, so down goes to the last.
        press(KeyCode.leftArrow)
        press(KeyCode.downArrow)
        #expect(mark == 11)
    }

    @Test func withNoMatchLettingGoOnlyCloses() {
        open()
        for _ in 0..<3 { press(6) }
        #expect(controller.session?.matches.isEmpty == true && notes.spoken.last == "No matches")
        controller.handle(.letGo(session: 1))
        #expect(desk.done.isEmpty && controller.session == nil)
    }

    @Test func whatTheKeyboardMarksIsSpoken() {
        settings.layout = .icons
        open()
        press(KeyCode.rightArrow)
        #expect(notes.spoken == ["Inbox, Mail", "Report, Editor"])
        // What the pointer marks isn't: VoiceOver tells about that itself.
        panel.onAction?(.mark(.window(10)))
        #expect(mark == 10 && notes.spoken.count == 2)
    }

    @Test func windowsThatOpenJoinAtTheEndAndClosedOnesGo() async {
        open()
        windows.desktop.window(12, of: 1, "New")
        windows.desktop.place(20, on: [])
        windows.desktop.survey.reports[2]?.windows[20] = nil
        windows.order = UseOrder()
        controller.windowsChanged()
        controller.windowsChanged()
        while notes.waits.isEmpty { await Task.yield() }
        #expect(notes.waits.count == 1 && listed == [10, 20, 11])
        notes.waits[0].resume()
        while listed.contains(20) { await Task.yield() }
        // Mail has no window any more, and is still within reach.
        #expect(listed == [10, 11, 12, -2] && mark == 11)
    }

    // MARK: - Closing and quitting

    @Test func whatIsMarkedOnceAWindowHasGoneIsSpoken() async {
        open()
        press(13)
        windows.desktop.survey.surfaces.removeAll { $0.id == 20 }
        windows.desktop.survey.reports[2]?.windows[20] = nil
        desk.open = []
        while listed.contains(20) { await Task.yield() }
        #expect(mark == 11 && notes.spoken == ["Inbox, Mail", "Report, Editor"])
    }

    @Test func aClosedWindowGoesOnlyWhenItHasGone() async throws {
        open()
        press(13)
        #expect(controller.session?.closing == [.window(20)] && listed == [10, 20, 11])
        // A second W changes nothing, and choosing it only closes the switcher.
        press(13)
        controller.handle(.letGo(session: 1))
        #expect(desk.done.filter { $0.hasPrefix("focus") }.isEmpty && controller.session == nil)
    }

    @Test func aWindowThatStaysIsNormalAgain() async {
        desk.closeWorks = false
        desk.open.insert(20)
        open()
        press(13)
        while controller.session?.closing.isEmpty == false { await Task.yield() }
        #expect(desk.done == ["close 20", "beep"] && listed == [10, 20, 11])
    }

    @Test func quittingTheLastAppClosesTheSwitcher() async {
        windows.desktop = MadeUpDesktop()
        windows.desktop.app("Editor", 1)
        windows.desktop.window(10, of: 1)
        windows.desktop.window(11, of: 1)
        open()
        press(12)
        #expect(controller.session?.closing == [.window(10), .window(11)])
        windows.desktop = MadeUpDesktop()
        desk.running = []
        while controller.session != nil { await Task.yield() }
        #expect(panel.model == nil && keys.state.withLock(\.closed) == [1] && desk.done == ["quit 1"])
    }

    // MARK: - The pointer

    @Test func aClickChoosesAndOneElsewhereLeaves() {
        open()
        panel.onAction?(.choose(.window(11)))
        #expect(desk.done == ["focus 11"] && controller.session == nil)
        open(.apps, 2)
        panel.onAction?(.leave)
        #expect(desk.done == ["focus 11"] && controller.session == nil)
        #expect(keys.state.withLock(\.closed) == [1, 2])
    }
}

// MARK: - The highlight

extension SwitcherControllerTests {
    @Test(arguments: [false, true])
    func theHighlightGlidesUnlessReduceMotionIsOn(reducesMotion: Bool) {
        notes.reducesMotion = reducesMotion
        open()
        #expect(panel.model?.glides == !reducesMotion)
        #expect(store["switcher.instantSelection"] as? Bool == true)
    }
}
