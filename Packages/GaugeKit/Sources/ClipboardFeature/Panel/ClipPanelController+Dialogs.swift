import AppKit

/// The keys and the focus while something lies over the cards: a dialog or Quick Look.
extension ClipPanelController {
    /// A dialog opened, or the one that was open closed.
    func dialogChanged() {
        guard isOpen, let panel else { return }
        guard let dialog = model.dialog else {
            returnFocus()
            // It may have stayed open only for what was typed.
            return closeWithoutKeys()
        }
        quickLook.close()
        cardDrag.cancel()
        dropsHeldKeys = true
        // What is typed from now on isn't for the search. Until the dialog's field is there, it waits.
        _ = panel.makeFirstResponder(nil)
        if case .delete = dialog { panel.stopWaiting() } else { panel.waitForField(from: desktop.uptime()) }
    }

    /// Whether a dialog has something that was typed and isn't saved.
    var holdsChanges: Bool { model.form?.hasChanges == true }

    /// The panel has the keyboard again, by a click that may have been beside the dialog's field.
    func returnToField() {
        // Once the click is done.
        Task { if isOpen, model.form != nil, panel?.isEditing == false { panel?.contentView?.focusDialogField() } }
    }

    /// Gives the keyboard back to the search field, once SwiftUI lets it be used again.
    func returnFocus() {
        guard isOpen, let panel else { return }
        panel.waitForField(from: desktop.uptime())
        Task { [opening] in
            for _ in 0..<100 {
                guard isOpen, opening == self.opening, model.dialog == nil, !quickLook.isOpen else { return }
                panel.contentView?.layoutSubtreeIfNeeded()
                if SearchField.takeKeyboard(in: panel.contentView) { return }
                try? await Task.sleep(for: .milliseconds(10))
            }
        }
    }

    /// Does what the key of `event` is for in the dialog or Quick Look. False when it is for a field or button there,
    /// and nil when nothing lies over the cards.
    func takeInCover(_ event: NSEvent, in panel: ClipPanel) -> Bool? {
        if let form = model.form { return take(event, for: form, in: panel) }
        return quickLook.isOpen ? takeInQuickLook(event, in: panel) : nil
    }

    /// Does what the key of `event` is for in the dialog. False when it is for its field or buttons.
    private func take(_ event: NSEvent, for form: DialogForm, in panel: ClipPanel) -> Bool {
        if !event.isARepeat { dropsHeldKeys = false }
        // It was pressed for what was there before.
        if dropsHeldKeys { return true }
        var writesReturn = false
        if case .edit = form.dialog { writesReturn = true }
        switch PanelKeys.dialogCommand(for: event, writesReturn: writesReturn, isComposing: panel.isComposing) {
        case nil: return false
        case .cancel: form.cancel()
        case .confirm: form.confirm()
        case .ignore: break
        }
        return true
    }

    /// Does what the key of `event` is for in Quick Look.
    private func takeInQuickLook(_ event: NSEvent, in panel: ClipPanel) -> Bool {
        switch PanelKeys.quickLookCommand(for: event, hasSelection: panel.hasSelectedText) {
        case nil: return false
        case .close, .action(.quickLook): quickLook.close()
        case .move(let step): model.move(step)
        case .action(let action): model.press(action)
        default: break
        }
        return true
    }
}

/// Dragging cards out, and the windows of menus.
extension ClipPanelController {
    func connectDrag() {
        cardDrag.model = model
        cardDrag.drag = desktop.drag
        cardDrag.onEnd = { [weak self] ids, isTaken in
            guard let self else { return }
            if isTaken { Task { await self.model.moveToFront(ids) } }
            // It may have been closed meanwhile, as when the screen was locked.
            guard isOpen else { return }
            if isTaken || wentElsewhere { close() } else { closeWithoutKeys() }
        }
    }

    /// Looks at the mouse for a drag. True when one begins with `event`.
    func followMouse(_ event: NSEvent) -> Bool {
        guard isOpen, model.dialog == nil, !quickLook.isOpen, let panel, cardDrag.follow(event, in: panel)
        else { return false }
        wentElsewhere = false
        // The views don't hear that the button goes up.
        panel.releaseMouse()
        return true
    }

    /// Keeps menus out of what others see of the screen too: they have the names of collections. To be called as one
    /// opens.
    func hideMenus() {
        setMenuSharing()
        // Its window may come only now.
        RunLoop.main.perform(inModes: [.eventTracking]) { [weak self] in
            MainActor.assumeIsolated { self?.setMenuSharing() }
        }
    }

    private func setMenuSharing() {
        guard isOpen else { return }
        guard model.settings.hidesFromCapture else { return }
        for window in desktop.menuWindows() where !hiddenMenus.contains(window) {
            window.sharingType = .none
            hiddenMenus.append(window)
        }
    }

    /// Gives the windows of menus back as they were, once they have faded: macOS uses them for Gauge's other menus too.
    func freeMenus() {
        guard !hiddenMenus.isEmpty else { return }
        Task { [sleep = model.recorder.mac.sleep] in
            await sleep(.seconds(2))
            guard menu == nil else { return }
            for window in hiddenMenus { window.sharingType = .readOnly }
            hiddenMenus = []
        }
    }
}
