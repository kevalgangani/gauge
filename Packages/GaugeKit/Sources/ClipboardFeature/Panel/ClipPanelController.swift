import AppKit
import SwiftUI

/// Opens the panel, gives its keys to the list, and closes it as soon as the user is elsewhere.
@MainActor
final class ClipPanelController {
    /// How far it rises when it opens, and for how long.
    private static let rise: (distance: CGFloat, duration: TimeInterval) = (12, 0.15)

    let model: PanelModel
    private(set) var panel: ClipPanel?
    /// Whether the user opened it. It shows a moment later, once the list was read.
    private(set) var isOpen = false
    /// Whether its window is there.
    private(set) var isShown = false
    /// Opens the menu with all actions.
    var showMenu: () -> Void = {}

    private let desktop: PanelDesktop
    /// A new number each time it is opened.
    private var opening = 0
    private var screen: PanelDesktop.Screen?
    private var observers: [(center: NotificationCenter, token: any NSObjectProtocol)] = []
    private var lockObserver: LockObserver?
    /// Whether a menu of Gauge is open, which can have the keyboard.
    private var isInMenu = false

    init(model: PanelModel, desktop: PanelDesktop = PanelDesktop()) {
        self.model = model
        self.desktop = desktop
        model.closePanel = { [weak self] in self?.close() }
        model.showInFinder = { [weak self] urls in
            self?.close()
            desktop.showInFinder(urls)
        }
    }

    /// The view in the window.
    private var content: some View { PanelPlaceholder(model: model) }

    // MARK: Opening and closing

    func toggle() {
        if isOpen { close() } else { open() }
    }

    /// Opens it on the screen with the pointer. What is chosen goes into the app that is in front now, unless that
    /// is Gauge.
    func open() {
        guard !isOpen else { return }
        isOpen = true
        opening += 1
        let front = model.recorder.mac.frontPID()
        let app = front == getpid() ? nil : front
        watch(from: app)
        Task { [opening] in
            guard isOpen, opening == self.opening else { return }
            await model.willOpen(from: app)
            guard isOpen, opening == self.opening else { return }
            show()
        }
    }

    /// Closes it at once. No window of the panel has the keyboard when this returns.
    func close() {
        guard isOpen else { return }
        // First, as the window tells that it loses the keyboard.
        isOpen = false
        stopWatching()
        hide()
        model.didClose()
    }

    private func show() {
        guard let screen = desktop.screenWithPointer() else { return close() }
        self.screen = screen
        let panel = panel ?? makePanel()
        // A new one each time, so nothing of the last time is left in it.
        let host = NSHostingView(rootView: content)
        // The screen alone decides the size.
        host.sizingOptions = []
        panel.contentView = host
        let frame = PanelPlacement.frame(in: screen.visible)
        isShown = true
        guard desktop.isOnScreen, !desktop.reducesMotion() else {
            move(panel, to: frame, alpha: 1)
            takeKeys(panel)
            return
        }
        move(panel, to: frame.offsetBy(dx: 0, dy: -Self.rise.distance), alpha: 0)
        takeKeys(panel)
        move(panel, to: frame, alpha: 1, over: Self.rise.duration)
    }

    private func takeKeys(_ panel: ClipPanel) {
        guard desktop.isOnScreen else { return }
        panel.orderFrontRegardless()
        panel.makeKey()
    }

    private func hide() {
        guard isShown, let panel else { return }
        isShown = false
        panel.orderOut(nil)
        panel.contentView = nil
        // Ends the rising, if it was closed that soon.
        move(panel, to: panel.frame, alpha: 1)
    }

    /// With a duration of 0 it ends one that is still moving.
    private func move(_ panel: ClipPanel, to frame: CGRect, alpha: CGFloat, over duration: TimeInterval = 0) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().setFrame(frame, display: true)
            panel.animator().alphaValue = alpha
        }
    }

    private func makePanel() -> ClipPanel {
        let panel = ClipPanel()
        panel.onKey = { [weak self] in self?.take($0) == true }
        self.panel = panel
        followHiding()
        return panel
    }

    /// Keeps the panel out of what others see of the screen, or no longer, as soon as the setting changes.
    private func followHiding() {
        let isHidden = withObservationTracking {
            model.settings.hidesFromCapture
        } onChange: { [weak self] in
            // It has its new value only after this.
            Task { @MainActor in self?.followHiding() }
        }
        panel?.sharingType = isHidden ? .none : .readOnly
    }
}

/// The keys.
extension ClipPanelController {
    /// Does what the key of `event` is for. False when it is for the search field, or for a dialog.
    private func take(_ event: NSEvent) -> Bool {
        guard isShown, model.dialog == nil, let panel else { return false }
        let command = PanelKeys.command(
            for: event, searchIsEmpty: model.search.isEmpty, searchHasSelection: panel.hasSelectedText,
            isComposing: panel.isComposing)
        guard let command else { return false }
        if case .move(let step) = command {
            model.move(step)
        } else if !event.isARepeat {
            // Held a little too long, a key would delete one item after the other.
            run(command)
        }
        return true
    }

    private func run(_ command: PanelCommand) {
        switch command {
        case .move(let step): model.move(step)
        case .action(let action): Task { await model.perform(action) }
        case .quickPaste(let number): Task { await model.quickPaste(number) }
        case .menu: showMenu()
        case .close: close()
        case .selectAll: model.selectAll()
        }
    }
}

/// What closes it.
extension ClipPanelController {
    /// From now on closes it when the user goes elsewhere. `app` is the one in front.
    private func watch(from app: pid_t?) {
        isInMenu = false
        on(NSWindow.didResignKeyNotification) { $0.closeWithoutKeys() }
        on(NSMenu.didBeginTrackingNotification) { $0.isInMenu = true }
        on(NSMenu.didEndTrackingNotification) {
            $0.isInMenu = false
            $0.closeWithoutKeys()
        }
        on(NSApplication.didChangeScreenParametersNotification) { $0.followScreen() }
        on(NSWorkspace.didActivateApplicationNotification, from: desktop.workspace) {
            // macOS can tell late of the one it was opened from. Of Gauge the keyboard tells.
            let front = $0.model.recorder.mac.frontPID()
            if front != app, front != getpid() { $0.close() }
        }
        for name in [
            NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.willSleepNotification,
            NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification,
        ] {
            on(name, from: desktop.workspace) { $0.close() }
        }
        lockObserver = LockObserver(desktop.locks) { [weak self] in self?.close() }
    }

    /// Runs `action` at each notification called `name`, which all come on the main thread.
    private func on(
        _ name: Notification.Name, from center: NotificationCenter? = nil,
        _ action: @escaping @MainActor (ClipPanelController) -> Void
    ) {
        let center = center ?? desktop.center
        let token = center.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { if let self { action(self) } }
        }
        observers.append((center, token))
    }

    private func stopWatching() {
        for (center, token) in observers { center.removeObserver(token) }
        observers = []
        lockObserver?.stop()
        lockObserver = nil
    }

    /// Closes it if neither it nor anything of its own has the keyboard. That is known only once the window that gets
    /// it has it.
    private func closeWithoutKeys() {
        Task { [opening] in
            guard isShown, opening == self.opening, !isInMenu, let panel, !desktop.hasKeys(panel) else { return }
            close()
        }
    }

    /// Keeps it along the bottom when its screen or the Dock changes, and closes it when the screen is gone.
    private func followScreen() {
        guard isShown, let panel else { return }
        guard let now = desktop.screens().first(where: { $0.id == screen?.id }) else { return close() }
        guard now != screen else { return }
        screen = now
        move(panel, to: PanelPlacement.frame(in: now.visible), alpha: 1)
    }
}

/// Hears that the screen was locked.
@MainActor
private final class LockObserver {
    private let center: NotificationCenter
    private let action: () -> Void

    init(_ center: NotificationCenter, action: @escaping () -> Void) {
        self.center = center
        self.action = action
        if let center = center as? DistributedNotificationCenter {
            // Otherwise macOS may keep it until Gauge is the active app, which it isn't then.
            center.addObserver(
                self, selector: #selector(wasLocked), name: PanelDesktop.locked, object: nil,
                suspensionBehavior: .deliverImmediately)
        } else {
            center.addObserver(self, selector: #selector(wasLocked), name: PanelDesktop.locked, object: nil)
        }
    }

    func stop() { center.removeObserver(self) }

    @objc private func wasLocked() { action() }
}
