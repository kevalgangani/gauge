import AppKit

extension AppSwitcher {
    /// How far the pointer moves before hovering selects, in points.
    static let hoverThreshold: CGFloat = 4
    /// Trackpad scrolling moves one entry per this many points.
    static let trackpadStep = 30.0
    /// A pause in scrolling longer than this starts counting afresh.
    static let scrollPause: TimeInterval = 0.25

    func handle(_ event: KeyTapEvent) {
        switch event {
        case .key(let action): handle(action)
        case .mouseDown(let point, let middle): mouseDown(at: point, middle: middle)
        case .scroll(let delta, let continuous, let momentum): scroll(delta, continuous: continuous, momentum: momentum)
        case .recordingCancelled: stopRecording()
        case .recorded(let shortcut): recorded(shortcut)
        }
    }

    private func handle(_ action: SwitcherKeyAction) {
        if case .open(let scope, let backwards) = action {
            open(scope, backwards: backwards)
            return
        }
        guard var session else {
            tap?.set(mode: .closed)
            return
        }
        if move(action, in: &session) {
            self.session = session
            return
        }
        switch action {
        case .commit: commit()
        case .cancel: cancelSession()
        case .closeWindow: close(session.selected)
        case .quitApp: quit(session.selected)
        default: break
        }
    }

    /// Moves the selection or edits the filter; false for any other action.
    private func move(_ action: SwitcherKeyAction, in session: inout SessionState) -> Bool {
        switch action {
        case .next(let isRepeat): session.step(by: 1, isRepeat: isRepeat)
        case .previous(let isRepeat): session.step(by: -1, isRepeat: isRepeat)
        case .left: session.step(by: -1, isRepeat: false)
        case .right: session.step(by: 1, isRepeat: false)
        case .rowUp: session.row(down: false, columns: gridColumns)
        case .rowDown: session.row(down: true, columns: gridColumns)
        case .cycleAppWindows(let backwards): cycle(&session, backwards: backwards)
        case .type(let text): session.type(text)
        case .deleteBackward: deleteBackward(&session)
        default: return false
        }
        return true
    }

    /// Deletes the last typed character; once nothing is typed, W and Q act again.
    private func deleteBackward(_ session: inout SessionState) {
        session.deleteBackward()
        if session.query.isEmpty { tap?.set(mode: .open(session.shortcut, queryIsEmpty: true)) }
    }

    /// The Windows shortcut while open: steps through a Windows session, else through the
    /// selected app's windows.
    private func cycle(_ session: inout SessionState, backwards: Bool) {
        if session.scope == .frontApp {
            session.step(by: backwards ? -1 : 1, isRepeat: false)
        } else {
            session.cycleAppWindows(backwards: backwards)
        }
    }

    // MARK: - Opening and closing

    private func open(_ scope: SessionScope, backwards: Bool) {
        let snapshot = inventory.snapshot
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let screen = placementScreen(source: nil)
        var options = sessionOptions()
        if preferences.currentDisplayOnly { options.display = screen.flatMap(Self.globalFrame) }
        let request = SessionRequest(scope: scope, source: source(front: front, in: snapshot), backwards: backwards)
        let list = SessionList.make(
            from: snapshot.entries, request: request, options: options, history: inventory.history,
            frontToBack: snapshot.frontToBack)
        guard !list.entries.isEmpty else {
            tap?.set(mode: .closed)
            NSSound.beep()
            return
        }
        let shortcut = scopeShortcut(scope)
        session = SessionState(scope: scope, shortcut: shortcut, list: list)
        hoverAnchor = NSEvent.mouseLocation
        scheduleShow()
        inventory.refresh()
        if preferences.layout != .simple {
            let windows = list.entries.compactMap(\.windowID)
            previews.request(windows, scale: preferences.previewSize.scale, pausedApps: preferences.previewPausedApps)
        }
    }

    private func scheduleShow() {
        pendingShow?.cancel()
        let delay = TimeInterval(preferences.appearanceDelay) / 1000
        guard delay > 0 else {
            showPanel()
            return
        }
        let work = DispatchWorkItem { [weak self] in self?.showPanel() }
        pendingShow = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    private func showPanel() {
        guard let session else { return }
        isPanelShown = true
        panel.show(on: placementScreen(source: session.source))
    }

    /// Switches to the selected entry and closes the switcher.
    func commit() {
        guard let session, let target = session.selected else {
            cancelSession()
            return
        }
        // A window being closed is gone; switching to it would bring nothing.
        if session.closing.contains(target.id) {
            cancelSession()
            return
        }
        let source = session.source
        cancelSession()
        if target.id == source?.id { return }
        inventory.recordSwitch(to: target, from: source)
        activator.activate(target, from: source)
    }

    /// Closes the switcher without switching.
    func cancelSession() {
        pendingShow?.cancel()
        pendingShow = nil
        session = nil
        if isPanelShown { panel.hide() }
        isPanelShown = false
        previews.cancel()
        scrollAccumulated = 0
        if case .open = tap?.currentMode { tap?.set(mode: .closed) }
    }

    // MARK: - Pointer

    /// The pointer moved over the entry at `position`; selects it once the pointer has
    /// really moved since the panel opened.
    func hovered(_ position: Int) {
        guard !preferences.ignoresHover, var session else { return }
        let point = NSEvent.mouseLocation
        if let anchor = hoverAnchor {
            guard hypot(point.x - anchor.x, point.y - anchor.y) > Self.hoverThreshold else { return }
            hoverAnchor = nil
        }
        session.select(position)
        self.session = session
    }

    /// The entry at `position` was clicked.
    func clicked(_ position: Int) {
        guard var session else { return }
        session.select(position)
        self.session = session
        commit()
    }

    private func mouseDown(at point: CGPoint, middle: Bool) {
        guard session != nil else { return }
        let inside = panel.contains(globalPoint: point)
        if middle {
            if inside, let entry = panel.hoveredEntry { close(entry) }
            return
        }
        if !inside { cancelSession() }
    }

    private func scroll(_ delta: Double, continuous: Bool, momentum: Bool) {
        guard var session, !momentum, delta != 0 else { return }
        if !continuous {
            session.step(by: delta < 0 ? 1 : -1, isRepeat: true)
            self.session = session
            return
        }
        let now = Date.now
        if now.timeIntervalSince(lastScroll) > Self.scrollPause || (scrollAccumulated * delta) < 0 {
            scrollAccumulated = 0
        }
        lastScroll = now
        scrollAccumulated += delta
        guard abs(scrollAccumulated) >= Self.trackpadStep else { return }
        session.step(by: scrollAccumulated < 0 ? 1 : -1, isRepeat: true)
        scrollAccumulated = 0
        self.session = session
    }
}
