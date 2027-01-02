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

/// The window of the queue. It floats over everything and never takes the keyboard, so the app in front keeps it and
/// gets what is pasted.
final class QueuePanel: NSPanel {
    static let width: CGFloat = 272
    /// How far it is from the edges.
    private static let inset: CGFloat = 14
    private static let mostHeight: CGFloat = 334
    /// What is left free below it, so the history along the bottom of the screen isn't covered.
    private static let roomBelow: CGFloat = 380
    /// How high it may be where that leaves little.
    private static let leastLimit: CGFloat = 200

    /// How high it may get in `visible`, the part of a screen that neither the menu bar nor the Dock takes.
    static func limit(in visible: CGRect) -> CGFloat {
        let wanted = min(mostHeight, max(visible.height - roomBelow, leastLimit))
        return max(0, min(wanted, visible.height - 2 * inset))
    }

    /// At the top right of `visible`.
    static func frame(height: CGFloat, in visible: CGRect) -> CGRect {
        CGRect(x: visible.maxX - inset - width, y: visible.maxY - inset - height, width: width, height: height)
    }

    init() {
        super.init(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .statusBar
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        animationBehavior = .none
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isMovable = false
        isExcludedFromWindowsMenu = true
        // Gauge is hardly ever the active app while it is open.
        allowsToolTipsWhenApplicationIsInactive = true
        worksWhenModal = true
        // Nobody sees it. VoiceOver says it.
        title = String(localized: "Paste queue", bundle: .module)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Takes the first click. Every click is one, as the window never gets the keyboard.
private final class FirstClickView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Shows the box while the queue is open, and keeps it in its place.
@MainActor
final class QueueBoxController {
    private(set) var panel: QueuePanel?

    private let queue: PasteQueue
    private let settings: ClipboardSettings
    private let desktop: QueueDesktop
    let pictures: CardPictures
    /// Runs when it opened or closed, or went elsewhere, but not when it only got longer.
    var onMove: () -> Void = {}
    /// The items whose pictures may be kept.
    private var shown: Set<Int64> = []
    /// Where it was opened; nil while it is closed.
    private var screen: QueueDesktop.Screen?
    private var observer: (any NSObjectProtocol)?

    /// `helper` makes the pictures small that Gauge doesn't open itself. It is the one of the history's panel.
    init(
        queue: PasteQueue, settings: ClipboardSettings, desktop: QueueDesktop = QueueDesktop(),
        helper: PictureHelper = PictureHelper()
    ) {
        pictures = CardPictures(store: queue.store, icons: AppIcons(), helper: helper)
        (self.queue, self.settings, self.desktop) = (queue, settings, desktop)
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
        let panel = panel ?? QueuePanel()
        self.panel = panel
        panel.sharingType = sharing
        if screen != nil { return place() }
        screen = desktop.screenWithPointer() ?? desktop.screens().first
        panel.contentView = FirstClickView(rootView: QueueBox(queue: queue, pictures: pictures))
        watchScreens()
        place()
        desktop.show(panel)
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

    /// Makes the window as high as its rows need, and keeps its top where it is.
    private func place() {
        guard let panel, let screen else { return }
        let room = CGSize(width: QueuePanel.width, height: QueuePanel.limit(in: screen.visible))
        let frame = QueuePanel.frame(height: height(in: room), in: screen.visible)
        guard frame != panel.frame else { return }
        panel.setFrame(frame, display: true)
        // It follows the shape of what is drawn, which macOS only looks at when told to.
        panel.invalidateShadow()
    }

    private func height(in room: CGSize) -> CGFloat {
        // Measuring lays out every row, which takes longer with each, and these fill the room in any case.
        guard CGFloat(queue.entries.count) * QueueRow.height < room.height else { return room.height }
        let size = NSHostingController(rootView: QueueBox(queue: queue)).sizeThatFits(in: room)
        return min(size.height.rounded(.up), room.height)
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
        self.screen = now
        place()
        onMove()
    }
}
