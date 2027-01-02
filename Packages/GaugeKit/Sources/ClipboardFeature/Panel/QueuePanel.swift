import AppKit
import SwiftUI

/// What the queue's box asks the Mac. Tests answer themselves.
@MainActor
struct QueueDesktop {
    /// A screen, and the part of it that neither the menu bar nor the Dock takes.
    struct Screen: Equatable {
        let id: CGDirectDisplayID
        let visible: CGRect
    }

    /// Every screen there is, the main one first.
    var screens: () -> [Screen] = { NSScreen.screens.compactMap(Screen.init) }
    /// The one with the pointer.
    var screenWithPointer: () -> Screen? = {
        NSScreen.screens.first { NSMouseInRect(NSEvent.mouseLocation, $0.frame, false) }.flatMap(Screen.init)
    }
    var show: (NSPanel) -> Void = { $0.orderFrontRegardless() }
    /// Runs something as soon as the mouse button is up. macOS tells an app that its window moves, and not when the
    /// user lets go of it.
    var whenReleased: (@escaping @MainActor () -> Void) -> Void = { action in
        Task { @MainActor in
            while NSEvent.pressedMouseButtons & 1 != 0 { try? await Task.sleep(for: .milliseconds(50)) }
            action()
        }
    }
    /// Tells of changes to the screens.
    var center = NotificationCenter.default
}

extension QueueDesktop.Screen {
    fileprivate init?(_ screen: NSScreen) {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        guard let id = screen.deviceDescription[key] as? CGDirectDisplayID else { return nil }
        self.init(id: id, visible: screen.visibleFrame)
    }
}

/// The window of the queue: a utility panel as macOS has them, which the user can move by its title. It floats over
/// everything and never takes the keyboard, so the app in front keeps it and gets what is pasted.
final class QueuePanel: NSPanel {
    static let width: CGFloat = 272
    /// How far it is from the edges at first.
    private static let inset: CGFloat = 14
    private static let mostHeight: CGFloat = 334
    /// What is left free below it at first, so the history along the bottom of the screen isn't covered.
    private static let roomBelow: CGFloat = 380
    /// How high it may be where that leaves little.
    private static let leastLimit: CGFloat = 200
    private static let style: NSWindow.StyleMask = [.titled, .closable, .utilityWindow, .nonactivatingPanel]

    /// What its title takes of its height.
    static let titleHeight = NSWindow.frameRect(forContentRect: .zero, styleMask: style).height

    /// How high it may get in `visible`, the part of a screen that neither the menu bar nor the Dock takes.
    static func limit(in visible: CGRect) -> CGFloat {
        let wanted = min(mostHeight, max(visible.height - roomBelow, leastLimit))
        return max(0, min(wanted, visible.height - 2 * inset))
    }

    /// With its top left corner at `corner`, moved as far as it takes to be within `visible`; without one at the top
    /// right.
    static func frame(height: CGFloat, at corner: CGPoint? = nil, in visible: CGRect) -> CGRect {
        let corner = corner ?? CGPoint(x: visible.maxX - inset - width, y: visible.maxY - inset)
        let left = max(min(corner.x, visible.maxX - width), visible.minX)
        let top = min(max(corner.y, visible.minY + height), visible.maxY)
        return CGRect(x: left, y: top - height, width: width, height: height)
    }

    init() {
        // What lies under the rows lies under the title too.
        super.init(
            contentRect: .zero, styleMask: Self.style.union(.fullSizeContentView), backing: .buffered, defer: true)
        titlebarAppearsTransparent = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        animationBehavior = .none
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        // A drag in it is for its rows.
        isMovableByWindowBackground = false
        isExcludedFromWindowsMenu = true
        // Gauge is hardly ever the active app while it is open.
        allowsToolTipsWhenApplicationIsInactive = true
        worksWhenModal = true
        title = String(localized: "Paste Queue", bundle: .module)
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Its controller keeps it within a screen, also while its rows come and go. macOS would do so in its own way when
    /// it is shown.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
}

/// Takes the first click. Every click is one, as the window never gets the keyboard.
private final class FirstClickView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Shows the box while the queue is open, and keeps it in its place.
@MainActor
final class QueueBoxController: NSObject {
    private(set) var panel: QueuePanel?

    private let queue: PasteQueue
    private let settings: ClipboardSettings
    private let desktop: QueueDesktop
    let pictures: CardPictures
    /// Runs when it opened or closed, or went elsewhere, but not when it only got longer.
    var onMove: () -> Void = {}
    /// The items whose pictures may be kept.
    private var shown: Set<Int64> = []
    /// The one it is on; nil while it is closed.
    private var screen: QueueDesktop.Screen?
    /// Where the user has put its top left corner, and on which screen. It lasts until that screen is gone or Gauge
    /// quits.
    private var chosen: (screen: CGDirectDisplayID, corner: CGPoint)?
    /// Whether the user moves it at the moment.
    private var isHeld = false
    /// Whether Gauge itself moves it.
    private var isPlacing = false
    private var observer: (any NSObjectProtocol)?

    /// `helper` makes the pictures small that Gauge doesn't open itself. It is the one of the history's panel.
    init(
        queue: PasteQueue, settings: ClipboardSettings, desktop: QueueDesktop = QueueDesktop(),
        helper: PictureHelper = PictureHelper()
    ) {
        pictures = CardPictures(store: queue.store, icons: AppIcons(), helper: helper)
        (self.queue, self.settings, self.desktop) = (queue, settings, desktop)
        super.init()
        follow()
    }

    /// Where it lies while it is open, as long as it can get.
    var longest: CGRect? {
        screen.map { QueuePanel.frame(height: QueuePanel.limit(in: $0.visible), in: $0.visible) }
    }

    /// Updates the window now and after each change of what it depends on.
    private func follow() {
        let before = longest
        withObservationTracking {
            update()
        } onChange: { [weak self] in
            // It has its new value only after this.
            Task { @MainActor in self?.follow() }
        }
        if longest != before { onMove() }
    }

    private func update() {
        let sharing: NSWindow.SharingType = settings.hidesFromCapture ? .none : .readOnly
        // What the height depends on.
        _ = (queue.entries, queue.refusal)
        forgetPictures()
        guard queue.isOpen else { return hide() }
        let panel = panel ?? makePanel()
        self.panel = panel
        panel.sharingType = sharing
        if screen != nil { return place() }
        let screens = desktop.screens()
        let last = chosen.flatMap { chosen in screens.first { $0.id == chosen.screen } }
        if last == nil { chosen = nil }
        screen = last ?? desktop.screenWithPointer() ?? screens.first
        let view = FirstClickView(rootView: QueueBox(queue: queue, pictures: pictures))
        // The window is as large as ``place()`` says.
        view.sizingOptions = []
        panel.contentView = view
        watchScreens()
        place()
        desktop.show(panel)
    }

    private func makePanel() -> QueuePanel {
        let panel = QueuePanel()
        panel.addTitlebarAccessoryViewController(QueueCount.beside(queue))
        panel.delegate = self
        return panel
    }

    /// Drops the small pictures of what isn't in the queue any more, and all once it is closed.
    private func forgetPictures() {
        let now = queue.isOpen ? Set(queue.entries.map(\.clip.id)) : []
        let gone = shown.subtracting(now)
        shown = now
        guard !gone.isEmpty else { return }
        Task { [pictures] in await pictures.thumbnails.forget(gone) }
    }

    private func hide() {
        guard screen != nil else { return }
        screen = nil
        if let observer { desktop.center.removeObserver(observer) }
        observer = nil
        panel?.orderOut(nil)
        panel?.contentView = nil
    }

    /// Makes the window as high as its rows need, and keeps its top where it is. Not while the user moves it.
    private func place() {
        guard let panel, let screen, !isHeld else { return }
        let room = CGSize(width: QueuePanel.width, height: QueuePanel.limit(in: screen.visible))
        let frame = QueuePanel.frame(height: height(in: room), at: chosen?.corner, in: screen.visible)
        guard frame != panel.frame else { return }
        isPlacing = true
        panel.setFrame(frame, display: true)
        isPlacing = false
        // It follows the shape of what is drawn, which macOS only looks at when told to.
        panel.invalidateShadow()
    }

    private func height(in room: CGSize) -> CGFloat {
        // Measuring lays out every row, which takes longer with each, and these fill the room in any case.
        guard CGFloat(queue.entries.count) * QueueRow.height < room.height else { return room.height }
        let size = NSHostingController(rootView: QueueBox(queue: queue)).sizeThatFits(in: room)
        return min(size.height.rounded(.up) + QueuePanel.titleHeight, room.height)
    }

    /// Follows its screen when the Dock or the resolution changes, and goes to the main one when its own is gone.
    private func watchScreens() {
        let name = NSApplication.didChangeScreenParametersNotification
        observer = desktop.center.addObserver(forName: name, object: nil, queue: nil) { [weak self] _ in
            MainActor.assumeIsolated { self?.followScreens() }
        }
    }

    private func followScreens() {
        let screens = desktop.screens()
        guard let screen, let now = screens.first(where: { $0.id == screen.id }) ?? screens.first else { return }
        if now.id != screen.id { chosen = nil }
        self.screen = now
        place()
        onMove()
    }
}

extension QueueBoxController: NSWindowDelegate {
    /// Its close button. The items stay.
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        queue.isOpen = false
        return false
    }

    func windowDidMove(_ notification: Notification) {
        guard !isPlacing, !isHeld, screen != nil else { return }
        isHeld = true
        desktop.whenReleased { [weak self] in self?.settle() }
    }

    /// Keeps it where the user has put it, on the screen that has most of it.
    private func settle() {
        isHeld = false
        guard let panel, let screen else { return }
        let frame = panel.frame
        func area(_ screen: QueueDesktop.Screen) -> CGFloat {
            let part = screen.visible.intersection(frame)
            return part.width * part.height
        }
        let now = desktop.screens().max { area($0) < area($1) }.flatMap { area($0) > 0 ? $0 : nil } ?? screen
        self.screen = now
        let corner = CGPoint(x: frame.minX, y: frame.maxY)
        // Not what was over the edge: it would go back there as soon as the Dock makes room.
        let held = QueuePanel.frame(height: frame.height, at: corner, in: now.visible)
        chosen = (now.id, CGPoint(x: held.minX, y: held.maxY))
        place()
    }
}
