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
        Task {
            guard isOpen, let panel else { return }
            model.hasKeyboard = desktop.hasKeys(panel)
            if model.form != nil, !panel.isEditing { panel.contentView?.focusDialogField() }
        }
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
        let command = PanelKeys.dialogCommand(
            for: event, writesReturn: writesReturn, isComposing: panel.isComposing)
        if form.isSaving {
            // Nothing can be changed or taken back now, but nobody has to wait for a slow disk. A text that isn't saved
            // after all is there again when its item is edited the next time.
            if command == .cancel { close() }
            return true
        }
        switch command {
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

/// Dragging cards out.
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

    /// Forgets an old drag, which would keep the panel open. None can be running when this is called.
    func forgetDrag() {
        cardDrag.forget()
        wentElsewhere = false
    }

    /// Looks at the mouse for a drag. True when one begins with `event`.
    func followMouse(_ event: NSEvent) -> Bool {
        if event.type == .leftMouseDown { forgetDrag() }
        guard isOpen, model.dialog == nil, !quickLook.isOpen, let panel, cardDrag.follow(event, in: panel)
        else { return false }
        // The views don't hear that the button goes up.
        panel.releaseMouse()
        return true
    }
}
