import AppKit

/// What the open switcher asks about windows. ``WindowRoster`` is the real one; tests use a fake.
@MainActor
protocol WindowSource: AnyObject {
    /// The app in front, and the window its typing goes to. A window that was just chosen counts
    /// as that window from the start, since its app can be slow to say so.
    var frontApp: pid_t? { get }
    var focusedWindow: CGWindowID? { get }
    /// Whether that window was chosen a moment ago and its app hasn't said yet that it has focus.
    var isFocusExpected: Bool { get }
    /// Which windows and apps were used last, up to this moment.
    func currentOrder() -> UseOrder
    func survey() -> WindowSurvey
    /// Asks apps for what may have been missed.
    func catchUp(with surfaces: [Surface])
    /// The user chose `window`.
    func chose(_ window: ListedWindow)
}

/// What the open switcher needs of its panel. ``PanelController`` is the real one.
@MainActor
protocol PanelShowing: AnyObject {
    var onAction: ((PanelAction) -> Void)? { get set }
    /// Shows `model` in the middle of `display`, which has its origin at the top left of the
    /// first one.
    func show(_ model: PanelModel, on display: CGRect, ignoresHover: Bool)
    /// The model shows something else now.
    func refresh()
    func hide()
}

/// Runs the switcher from the moment a shortcut is pressed until something is chosen or it is
/// left: what it lists, and what keys, scrolling and the pointer do.
@MainActor
final class SwitcherController {
    /// The parts it works with.
    struct Parts {
        let windows: any WindowSource
        let keys: any KeyWatching
        let panel: any PanelShowing
        let pictures: WindowPictures
        let activator: WindowActivator
        let closer: WindowCloser
        var beep: @MainActor () -> Void = { NSSound.beep() }
        /// Has VoiceOver say something.
        var speak: @MainActor (String) -> Void = { Speech.say($0) }
        /// Waits before the panel appears.
        var pause: (Duration) async throws -> Void = { try await Task.sleep(for: $0) }
        /// Whether the user asked macOS for less motion: the highlight then jumps.
        var reducesMotion: @MainActor () -> Bool = { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    }

    /// How long changes to windows are collected before the list follows. An app that opens several
    /// at once reports each by itself, and a terminal may rename one many times a second; a tenth
    /// of a second is hardly seen.
    static let collecting: Duration = .milliseconds(100)

    /// What the keys do while it is open.
    var sessionKeys = SessionKeys(table: ShortcutTable([:]), layout: KeyboardLayout(table: nil))

    private(set) var session: SwitcherSession?
    private(set) var isShown = false
    private let settings: SwitcherSettings
    private let parts: Parts
    private var opening: Opening?
    private var model: PanelModel?
    private var appearance: Task<Void, Never>?
    private var refreshing: Task<Void, Never>?

    /// How things were as the switcher opened, which the list keeps to until it closes.
    private struct Opening {
        /// The number the watching of keys gave this session. What still arrives for an earlier
        /// one is ignored.
        let number: Int
        let options: ListOptions
        let frontApp: pid_t?
        let focused: CGWindowID?
        let isFocusExpected: Bool
        let display: CGRect
    }

    init(settings: SwitcherSettings, parts: Parts) {
        self.settings = settings
        self.parts = parts
        parts.panel.onAction = { [weak self] in self?.handle($0) }
        parts.closer.onBegin = { [weak self] ids in self?.change { $0.beginClosing(ids) } }
        parts.closer.onStay = { [weak self] ids in self?.change { $0.stopClosing(ids) } }
        parts.closer.onGone = { [weak self] in self?.refresh() }
    }

    // MARK: - Opening

    private func open(_ match: ShortcutTable.Match, number: Int) {
        let start = ContinuousClock.now
        close()
        parts.activator.cancel()
        let windows = parts.windows
        let survey = windows.survey()
        let focused = windows.focusedWindow
        let opening = Opening(
            number: number, options: settings.listOptions, frontApp: windows.frontApp, focused: focused,
            isFocusExpected: windows.isFocusExpected, display: display(focused: focused, in: survey))
        let list = list(for: match.slot, from: survey, opening)
        parts.pictures.forgetAll(except: Set(survey.surfaces.map(\.id)))
        guard !list.entries.isEmpty else {
            parts.keys.close(session: number)
            parts.beep()
            return
        }
        self.opening = opening
        session = SwitcherSession(
            slot: match.slot, entries: list.entries,
            mark: list.firstMark(isBackwards: match.isBackwards, frontApp: opening.frontApp))
        appear(after: .milliseconds(settings.appearanceDelay) - (.now - start))
        windows.catchUp(with: survey.surfaces)
    }

    private func list(
        for slot: ShortcutSlot, from survey: WindowSurvey, _ opening: Opening, keeping kept: Set<EntryID> = []
    ) -> SwitcherList {
        ListBuilder(
            survey: survey, options: opening.options, order: parts.windows.currentOrder(),
            frontApp: opening.frontApp, focused: opening.focused, isFocusExpected: opening.isFocusExpected,
            panelDisplay: opening.display
        )
        .list(for: slot, keeping: kept)
    }

    /// The display to open on. The pointer's, when the window in use isn't known.
    private func display(focused: CGWindowID?, in survey: WindowSurvey) -> CGRect {
        let displays = survey.displays
        switch settings.placement {
        case .pointer: break
        case .menuBar: if let first = displays.first(where: { $0.origin == .zero }) { return first }
        case .activeWindow:
            let frame = survey.surfaces.first { $0.id == focused }?.frame
            if let frame, let display = ListBuilder.display(holding: frame, among: displays) { return display }
        }
        let pointer = CGEvent(source: nil)?.location ?? .zero
        return displays.first { $0.contains(pointer) } ?? displays.first ?? CGDisplayBounds(CGMainDisplayID())
    }

    private func appear(after delay: Duration) {
        guard delay > .zero else { return show() }
        appearance = Task { [weak self, pause = parts.pause] in
            do { try await pause(delay) } catch { return }
            if !Task.isCancelled { self?.show() }
        }
    }

    private func show() {
        guard !isShown, let opening, let session else { return }
        isShown = true
        let model = currentModel(session, opening)
        parts.panel.show(model, on: opening.display, ignoresHover: settings.ignoresHover)
        if takesPictures(opening) {
            let scale = NSScreen.screens.map(\.backingScaleFactor).max() ?? 2
            let side = model.look.metrics.longestPicture(in: model.look.layout) * scale
            parts.pictures.take(model.pictureOrder, longestSide: Int(side))
        }
        speakMark()
    }

    /// The model the panel shows or will show. Up and down need its columns even before that.
    private func currentModel(_ session: SwitcherSession, _ opening: Opening) -> PanelModel {
        if let model { return model }
        let look = PanelLook(
            layout: settings.layout, metrics: PanelMetrics(size: settings.previewSize),
            isMinimal: settings.minimalPreviews, maximumColumns: settings.maximumColumns,
            showsHints: settings.showsHints,
            available: opening.display.insetBy(dx: PanelMetrics.margin, dy: PanelMetrics.margin).size)
        let workspace = NSWorkspace.shared
        let model = PanelModel(
            session: session, look: look, pictures: parts.pictures,
            hints: settings.showsHints ? PanelHints.hints(for: sessionKeys.table) : [],
            glides: !parts.reducesMotion(),
            isSolid: workspace.accessibilityDisplayShouldReduceTransparency)
        self.model = model
        return model
    }

    private func takesPictures(_ opening: Opening) -> Bool {
        guard settings.layout.showsPictures else { return false }
        let front = opening.frontApp.flatMap { NSRunningApplication(processIdentifier: $0)?.bundleIdentifier }
        return front.map { !settings.previewPausedApps.contains($0) } ?? true
    }

    // MARK: - While it is open

    /// Changes the session and shows it as it is then.
    private func change(_ change: (inout SwitcherSession) -> Void) {
        guard var session else { return }
        change(&session)
        guard session != self.session else { return }
        self.session = session
        model?.show(session)
        guard isShown, let model else { return }
        parts.pictures.prefer(model.pictureOrder)
        parts.panel.refresh()
    }

    /// Changes it by the keyboard, after which VoiceOver says what is marked if that is new.
    private func changeByKeyboard(_ change: (inout SwitcherSession) -> Void) {
        let mark = session?.mark
        self.change(change)
        if session?.mark != mark { speakMark() }
    }

    private func speakMark() {
        guard isShown, let session else { return }
        parts.speak(
            session.markedEntry.map(EntryState.spoken) ?? String(localized: "No matches", bundle: .module))
    }

    /// Something about the windows there are has changed.
    func windowsChanged() {
        guard session != nil, refreshing == nil else { return }
        refreshing = Task { [weak self, pause = parts.pause] in
            do { try await pause(Self.collecting) } catch { return }
            if !Task.isCancelled { self?.refresh() }
        }
    }

    /// Lists again what there is; new entries join at the end.
    private func refresh() {
        refreshing?.cancel()
        refreshing = nil
        guard let session, let opening else { return }
        let known = Set(session.entries.map(\.id))
        let list = list(for: session.slot, from: parts.windows.survey(), opening, keeping: known)
        change { $0.update(list.entries) }
        guard let entries = self.session?.entries, !entries.isEmpty else { return close() }
        // After W or Q, for example, when the marked entry has gone.
        if self.session?.mark != session.mark { speakMark() }
        if isShown, takesPictures(opening) {
            parts.pictures.add(entries.filter { !known.contains($0.id) }.compactMap(\.window?.id))
        }
    }

    // MARK: - Ending

    /// Closes it, changing nothing.
    func close() {
        appearance?.cancel()
        refreshing?.cancel()
        refreshing = nil
        if let opening { parts.keys.close(session: opening.number) }
        if isShown { parts.panel.hide() }
        parts.pictures.stop()
        isShown = false
        opening = nil
        session = nil
        model = nil
    }

    private func choose() {
        guard let session else { return }
        close()
        guard let entry = session.markedEntry, !session.closing.contains(entry.id) else { return }
        // Before it is noted as used, which is what focus is compared with. One that is only expected
        // to have focus may need another push.
        let focused = parts.windows.isFocusExpected ? nil : parts.windows.focusedWindow
        if let window = entry.window { parts.windows.chose(window) }
        parts.activator.bringForward(entry, focused: focused)
    }

    // MARK: - Keys

    /// Does what a signal of the key watching asks for.
    func handle(_ signal: KeySignal) {
        switch signal {
        case .open(let match, let number): open(match, number: number)
        case .press(let press, let number) where number == opening?.number:
            guard let session else { return }
            let command = sessionKeys.command(for: press, openedBy: session.slot, isFiltering: session.isFiltering)
            if let command { perform(command, in: session) }
        case .letGo(let number) where number == opening?.number: choose()
        case .scroll(let forward, let number) where number == opening?.number:
            changeByKeyboard { $0.move(forward: forward, wraps: false) }
        default: break
        }
    }

    private func perform(_ command: SessionCommand, in session: SwitcherSession) {
        switch command {
        case .move(let forward, let wraps): changeByKeyboard { $0.move(forward: forward, wraps: wraps) }
        case .moveVertically(let down): moveVertically(down: down, in: session)
        case .moveWithinApp(let forward): changeByKeyboard { $0.moveWithinApp(forward: forward) }
        case .choose: choose()
        case .cancel: close()
        case .closeWindow: closeWindow(session.markedEntry)
        case .quitApp: quitApp(session)
        case .deleteLast: changeByKeyboard { $0.deleteLast() }
        case .type(let text): changeByKeyboard { $0.type(text) }
        }
    }

    private func moveVertically(down: Bool, in session: SwitcherSession) {
        guard let opening else { return }
        let columns = currentModel(session, opening).plan.columns
        changeByKeyboard { session in
            if let columns {
                session.moveVertically(down: down, columns: columns)
            } else {
                session.move(forward: down, wraps: false)
            }
        }
    }

    /// One that is on its way out already isn't asked twice.
    private func closeWindow(_ entry: SwitcherEntry?) {
        guard let entry, session?.closing.contains(entry.id) == false else { return }
        parts.closer.close(entry)
    }

    private func quitApp(_ session: SwitcherSession) {
        guard let entry = session.markedEntry else { return }
        let all = session.entries.filter { $0.app.pid == entry.app.pid }.map(\.id)
        parts.closer.quit(entry, all: all)
    }

    // MARK: - The pointer and VoiceOver

    private func handle(_ action: PanelAction) {
        switch action {
        case .mark(let id): change { $0.mark(id) }
        case .choose(let id):
            change { $0.mark(id) }
            choose()
        case .close(let id): closeWindow(session?.entry(id))
        case .leave: close()
        }
    }
}

/// Has VoiceOver say things that aren't about the app in use.
@MainActor
enum Speech {
    static func say(_ text: String) {
        guard NSWorkspace.shared.isVoiceOverEnabled, let app = NSApp else { return }
        // What was marked before doesn't matter any more once the next one is.
        let priority = NSAccessibilityPriorityLevel.high.rawValue
        NSAccessibility.post(
            element: app.windows.first { $0 is SwitcherPanel } ?? app, notification: .announcementRequested,
            userInfo: [.announcement: text, .priority: priority])
    }
}
