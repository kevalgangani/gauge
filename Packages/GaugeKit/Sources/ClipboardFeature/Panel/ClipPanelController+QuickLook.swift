import AppKit

/// Quick Look, in a window of its own over the panel. The panel keeps the keyboard, and its cards can still be clicked.
extension ClipPanelController {
    func connectQuickLook() {
        model.quickLook = { [quickLook] in quickLook.show($0) }
        quickLook.onOpen = { [weak self] in
            guard let self, isOpen, let panel, let screen else { return }
            quickLookWindow.show(
                over: panel, in: screen.visible, isStill: desktop.reducesMotion(), add: desktop.addWindow)
        }
        quickLook.onClose = { [weak self] in
            self?.quickLookWindow.close()
            self?.returnFocus()
        }
    }

    /// Does what the key of `event` is for in Quick Look.
    func takeInQuickLook(_ event: NSEvent) -> Bool {
        let selected = quickLookWindow.panel.textWithSelection
        switch PanelKeys.quickLookCommand(for: event, hasSelection: selected != nil) {
        case nil:
            // The menu would copy from the panel, as that has the keyboard.
            guard let selected, PanelKeys.isCopy(event) else { return false }
            desktop.copy(selected)
        case .close, .action(.quickLook): quickLook.close()
        case .move(let step): model.move(step)
        case .action(let action): model.press(action)
        default: break
        }
        return true
    }

    /// A click on a card shows that one, and one between them or on their scroll bar does nothing to Quick Look. Any
    /// other closes it, and then does what it always does.
    func closeQuickLook(for event: NSEvent, in panel: ClipPanel) {
        guard event.type == .leftMouseDown, quickLook.isOpen, let content = panel.contentView,
            !CardMenuView.isAmongCards(event.locationInWindow, in: content)
        else { return }
        quickLook.close()
    }
}
