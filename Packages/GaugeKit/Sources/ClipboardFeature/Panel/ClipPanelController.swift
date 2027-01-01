import AppKit
import SwiftUI

/// Opens the panel, gives its keys to the list, and closes it as soon as the user is elsewhere.
@MainActor
final class ClipPanelController {
    /// How far it rises when it opens, and for how long.
    private static let rise: (distance: CGFloat, duration: TimeInterval) = (12, 0.15)

    let model: PanelModel
    private(set) var panel: ClipPanel?
    private(set) var isOpen = false
    let quickLook: QuickLook
    let cardDrag = CardDrag()
    /// Opens the menu with all actions.
    var showMenu: () -> Void = {}

    let desktop: PanelDesktop
    /// Keeps the pictures it made small, and knows which it couldn't, for as long as Gauge runs.
    private let helper: PictureHelper
    /// Lets the cards and Quick Look make one picture at a time.
    private let queue = PictureQueue()
    /// Has the helper forget what is deleted, also while the panel is closed.
    private let forgetting: Task<Void, Never>
    /// A new number each time it is opened.
    private(set) var opening = 0
    private var screen: PanelDesktop.Screen?
    private var observers: [(center: NotificationCenter, token: any NSObjectProtocol)] = []
    private var lockObserver: LockObserver?
    /// The menu of Gauge that is open, which can have the keyboard.
    private(set) var menu: NSMenu?
    /// Whether Gauge is about to give the focus to the app before it, as a dropdown was open. The panel loses the
    /// keyboard with that and takes it back.
    private var isGivingBack = false
    /// Whether keys that were down before a dialog opened do nothing in it.
    var dropsHeldKeys = false
    /// Whether the user went to another app or Space while dragging a card, which closes the panel only after that.
    var wentElsewhere = false
    private let menuHiding: MenuHiding
    private var stopWatchingClicks: (() -> Void)?
    /// When it closed because it lost the keyboard, in seconds since the Mac started.
    private var lostKeysAt: TimeInterval?

    init(model: PanelModel, desktop: PanelDesktop = PanelDesktop(), helper: PictureHelper = PictureHelper()) {
        self.model = model
        self.desktop = desktop
        menuHiding = MenuHiding(desktop.menuWindows)
        quickLook = QuickLook(
            model: model,
            pictures: Thumbnails(store: model.store, helper: helper, queue: queue, most: 2, areLarge: true))
        self.helper = helper
        forgetting = Task { [store = model.store, changes = model.store.changes()] in
            for await _ in changes { await helper.forgetDeleted(in: store) }
        }
        model.closePanel = { [weak self] in self?.close() }
        model.showInFinder = { [weak self] urls in
            self?.close()
            desktop.showInFinder(urls)
        }
        model.openURL = { [weak self] url in
            self?.close()
            desktop.openURL(url)
        }
        showMenu = { [weak self] in
            guard let self else { return }
            ClipMenu.open(for: self.model, in: panel, popUp: desktop.popUp)
        }
        model.quickLook = { [quickLook] in quickLook.show($0) }
        quickLook.onClose = { [weak self] in self?.returnFocus() }
        model.onDialog = { [weak self] in self?.dialogChanged() }
        connectDrag()
    }

    deinit { forgetting.cancel() }

    /// Drops the small pictures that are kept while it is closed.
    func forgetPictures() { Task { [helper] in await helper.forgetAll() } }

    /// The view in the window.
    private var content: some View {
        PanelView(
            model: model, quickLook: quickLook,
            openSettings: { [weak self, desktop] in
                self?.close()
                desktop.openSettings()
            }, onShow: { [weak self] in self?.updateShadow() },
            pictures: CardPictures(store: model.store, icons: AppIcons(), helper: helper, queue: queue))
    }

    // MARK: Opening and closing

    func toggle() {
        guard isOpen else { return open() }
        // It stayed open for what was typed, and a click on the icon took the keyboard, if it had it.
        if let panel, holdsChanges, !desktop.hasKeys(panel) { desktop.takeKeys(panel) } else { close() }
    }

    /// Opens or closes it for a click on the icon. Pressing the mouse button there can have closed it already, by
    /// taking the keyboard away. Then letting go doesn't open it again.
    func iconClicked() {
        if !isOpen, let lostKeysAt, let began = desktop.clickBegan(), began <= lostKeysAt { return }
        toggle()
    }

    /// Opens it on the screen with the pointer, with the keyboard, before this returns. The list comes a moment later.
    /// What is chosen goes into the app that is in front now, or that a dropdown of Gauge gives the focus back to.
    func open() {
        guard !isOpen, let screen = desktop.screenWithPointer() else { return }
        isOpen = true
        opening += 1
        let givenBack = desktop.giveBackFocus()
        let front = model.recorder.mac.frontPID()
        let app = givenBack ?? (front == getpid() ? nil : front)
        let loading = model.begin(from: app)
        menuHiding.lookBefore()
        watch()
        show(on: screen)
        if givenBack != nil { startGivingBack() }
        Task { [opening] in
            await loading.value
            guard isOpen, opening == self.opening else { return }
            updateShadow()
        }
    }

    /// Closes it at once. No window of the panel has the keyboard when this returns.
    func close() {
        guard isOpen else { return }
        // First, as the window tells that it loses the keyboard.
        isOpen = false
        stopWatching()
        endGivingBack()
        menu?.cancelTracking()
        menu = nil
        menuHiding.menuClosed(model.recorder.mac.sleep)
        quickLook.close()
        cardDrag.cancel()
        hide()
        model.didClose()
    }

    private func show(on screen: PanelDesktop.Screen) {
        self.screen = screen
        let panel = panel ?? makePanel()
        // A new one each time, so nothing of the last time is left in it.
        let host = NSHostingView(rootView: content)
        // The screen alone decides the size.
        host.sizingOptions = []
        panel.contentView = host
        panel.waitForField(from: desktop.uptime())
        let frame = PanelPlacement.frame(in: screen.visible)
        guard !desktop.reducesMotion() else {
            move(panel, to: frame, alpha: 1)
            host.layoutSubtreeIfNeeded()
            return desktop.takeKeys(panel)
        }
        move(panel, to: frame.offsetBy(dx: 0, dy: -Self.rise.distance), alpha: 0)
        // SwiftUI makes the search field now, which takes the focus, and not on a later turn.
        host.layoutSubtreeIfNeeded()
        desktop.takeKeys(panel)
        move(panel, to: frame, alpha: 1, over: Self.rise.duration)
    }

    private func hide() {
        guard let panel else { return }
        panel.orderOut(nil)
        panel.stopWaiting()
        // Also ends what makes a picture small.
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

    /// The shadow follows the shape of what is drawn, which it only looks at when told to.
    private func updateShadow() {
        panel?.contentView?.layoutSubtreeIfNeeded()
        panel?.displayIfNeeded()
        panel?.invalidateShadow()
    }

    private func makePanel() -> ClipPanel {
        let panel = ClipPanel()
        panel.onKey = { [weak self] in self?.take($0) == true }
        panel.onMouse = { [weak self] in self?.followMouse($0) == true }
        panel.onPress = { [weak self] in if self?.menu == nil { self?.menuHiding.lookBefore() } }
        panel.onClose = { [weak self] in self?.close() }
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
    /// Does what the key of `event` is for. False when it is for a field or the control with the focus.
    private func take(_ event: NSEvent) -> Bool {
        guard isOpen, let panel else { return false }
        // First, so that nothing behind a dialog or Quick Look gets a key.
        if let isTaken = takeInCover(event, in: panel) { return isTaken }
        return !panel.isForControl(event) && takeForCards(event, in: panel)
    }

    /// The panel's own keys. What is none of them is typed in the search field.
    private func takeForCards(_ event: NSEvent, in panel: ClipPanel) -> Bool {
        let command = PanelKeys.command(
            for: event, searchIsEmpty: model.search.isEmpty, searchHasSelection: panel.hasSelectedText,
            isComposing: panel.isComposing)
        switch command {
        case nil: return panel.typeInSearch(event)
        case .ignore: break
        case .move(let step): model.move(step)
        case .action(let action): model.press(action)
        case .quickPaste(let number): model.pressQuickPaste(number)
        case .menu: showMenu()
        case .close: close()
        case .selectAll: model.selectAll()
        }
        return true
    }
}

/// What closes it.
extension ClipPanelController {
    /// From now on closes it when the user goes elsewhere.
    private func watch() {
        on(NSWindow.didResignKeyNotification) { controller, _ in controller.closeWithoutKeys() }
        on(NSWindow.didBecomeKeyNotification) { controller, _ in controller.returnToField() }
        on(NSMenu.didBeginTrackingNotification) {
            $0.menu = $1 as? NSMenu
            if $0.model.settings.hidesFromCapture { $0.menuHiding.menuOpened() }
        }
        on(NSMenu.didEndTrackingNotification) { controller, _ in
            controller.menu = nil
            controller.menuHiding.menuClosed(controller.model.recorder.mac.sleep)
            controller.closeWithoutKeys()
        }
        on(NSApplication.didResignActiveNotification) { controller, _ in controller.takeKeysBack() }
        on(NSApplication.didHideNotification) { controller, _ in controller.close() }
        on(NSApplication.didChangeScreenParametersNotification) { controller, _ in controller.followScreen() }
        on(NSWorkspace.didActivateApplicationNotification, from: desktop.workspace) { controller, _ in
            // macOS can tell late of the one it was opened from. Of Gauge the keyboard tells.
            let front = controller.model.recorder.mac.frontPID()
            if front != controller.model.app, front != getpid() { controller.leave(for: front) }
        }
        on(NSWorkspace.activeSpaceDidChangeNotification, from: desktop.workspace) { controller, _ in
            controller.closeUnlessDragging()
        }
        for name in [
            NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification,
            NSWorkspace.sessionDidResignActiveNotification,
        ] {
            on(name, from: desktop.workspace) { controller, _ in controller.close() }
        }
        lockObserver = LockObserver(desktop.locks) { [weak self] in self?.close() }
    }

    /// Runs `action` with the object of each notification called `name`. They all come on the main thread.
    private func on(
        _ name: Notification.Name, from center: NotificationCenter? = nil,
        _ action: @escaping @MainActor (ClipPanelController, Any?) -> Void
    ) {
        let center = center ?? desktop.center
        let token = center.addObserver(forName: name, object: nil, queue: nil) { [weak self] notification in
            nonisolated(unsafe) let object = notification.object
            MainActor.assumeIsolated { if let self { action(self, object) } }
        }
        observers.append((center, token))
    }

    private func stopWatching() {
        for (center, token) in observers { center.removeObserver(token) }
        observers = []
        lockObserver?.stop()
        lockObserver = nil
    }

    /// A card is dragged to another app, and the panel waits for the drop.
    private func closeUnlessDragging() { if cardDrag.isDragging { wentElsewhere = true } else { close() } }

    /// The app `front` came to the front. What was typed in a dialog isn't lost by that: the user may look something
    /// up there. What is pasted later goes into that app then.
    private func leave(for front: pid_t?) { if holdsChanges { model.app = front } else { closeUnlessDragging() } }

    /// Closes it if neither it nor anything of its own has the keyboard. That is known only once the window that gets
    /// it has it.
    func closeWithoutKeys() {
        Task { [opening] in
            guard isOpen, opening == self.opening, menu == nil, !isGivingBack, !cardDrag.isDragging, !holdsChanges,
                let panel, !desktop.hasKeys(panel)
            else { return }
            lostKeysAt = desktop.uptime()
            close()
        }
    }

    /// From now on a lost keyboard doesn't close the panel, until the app before is in front. That app may hang and
    /// never come, and the user may go elsewhere first.
    private func startGivingBack() {
        guard let panel else { return }
        isGivingBack = true
        stopWatchingClicks = desktop.watchClicks(panel) { [weak self] in
            self?.endGivingBack()
            self?.closeWithoutKeys()
        }
        Task { [opening, sleep = model.recorder.mac.sleep] in
            await sleep(PanelModel.returnTime)
            guard isGivingBack, opening == self.opening else { return }
            endGivingBack()
            closeWithoutKeys()
        }
    }

    private func endGivingBack() {
        isGivingBack = false
        stopWatchingClicks?()
        stopWatchingClicks = nil
    }

    /// Gauge isn't the active app any more. If that was to give the focus back, the panel takes the keyboard again.
    private func takeKeysBack() {
        guard isGivingBack else { return }
        // The window hears of it in the same turn, before or after this.
        Task { [opening] in
            guard isOpen, isGivingBack, opening == self.opening, let panel else { return }
            endGivingBack()
            if !desktop.hasKeys(panel) { desktop.takeKeys(panel) }
        }
    }

    /// Keeps it along the bottom when its screen or the Dock changes, and closes it when the screen is gone.
    private func followScreen() {
        guard isOpen, let panel else { return }
        guard let now = desktop.screens().first(where: { $0.id == screen?.id }) else { return close() }
        guard now != screen else { return }
        screen = now
        move(panel, to: PanelPlacement.frame(in: now.visible), alpha: 1)
        updateShadow()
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
