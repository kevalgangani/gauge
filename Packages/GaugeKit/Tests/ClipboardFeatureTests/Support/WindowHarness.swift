import AppKit
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// The panel's window, which never shows, with a made-up desktop.
@MainActor
final class WindowHarness {
    static let first = PanelDesktop.Screen(id: 1, visible: CGRect(x: 0, y: 80, width: 1440, height: 790))
    static let second = PanelDesktop.Screen(id: 2, visible: CGRect(x: 1440, y: 0, width: 1920, height: 1055))

    /// Whether the panel of a test takes clicks at the moment.
    static var isClickable = false

    let harness: PanelHarness
    private(set) var controller: ClipPanelController
    let center = NotificationCenter()
    let workspace = NotificationCenter()
    let locks = NotificationCenter()
    var screens = [first, second]
    var pointer = first
    /// Whether the panel, or something of it, has the keyboard.
    var hasKeys = true
    /// How often the panel took the keyboard.
    private(set) var keyTakings = 0
    /// The app that gets the focus back from a dropdown.
    var givenBack: pid_t?
    /// When the mouse button was pressed.
    var clickBegan: TimeInterval?
    /// The time, in seconds since the Mac started.
    var uptime: TimeInterval = 100
    /// Runs when the user clicks somewhere else; nil while nobody wants to know.
    private(set) var clickElsewhere: (@MainActor () -> Void)?
    /// Whether the time in which the focus has to be given back isn't over.
    var isPatient = true
    private(set) var shownInFinder: [URL] = []
    private(set) var opened: [URL] = []
    /// Whether the panel was open each time it asked for Settings.
    private(set) var settingsAsked: [Bool] = []
    /// The menus that were to open, and where in the window.
    private(set) var menus: [(menu: NSMenu, place: CGPoint)] = []

    /// The windows of open menus.
    var menuWindows: [NSWindow] = []
    /// What others could see of each window that was added to the panel, when it was.
    private(set) var added: [NSWindow.SharingType] = []
    /// Where each of them was then.
    private(set) var addedPlaces: [CGRect] = []
    /// What was selected in Quick Look and copied.
    private(set) var copied: [String] = []
    /// What was dragged out of the panel.
    private(set) var drags: [[NSDraggingItem]] = []

    var model: PanelModel { harness.model }
    var panel: ClipPanel { get throws { try #require(controller.panel) } }

    /// Runs `body` with a window that is closed.
    static func run(
        helper: PictureHelper = PictureHelper(program: nil), _ body: @MainActor (WindowHarness) async throws -> Void
    ) async throws {
        try await PanelHarness.run { harness async throws in
            let window = WindowHarness(harness, helper)
            try await body(window)
            window.controller.close()
            window.isPatient = false
        }
    }

    private init(_ harness: PanelHarness, _ helper: PictureHelper) {
        self.harness = harness
        controller = ClipPanelController(
            model: harness.model, desktop: PanelDesktop(takeKeys: { _ in }, popUp: { _, _, _ in }))
        controller = ClipPanelController(model: harness.model, desktop: desktop, helper: helper)
        harness.mac.whileWaiting = { await self.wait($0) }
    }

    /// The made-up Mac waits for nothing but this.
    func wait(_ duration: Duration) async {
        while duration == .seconds(1), isPatient { try? await Task.sleep(for: .milliseconds(1)) }
    }

    var desktop: PanelDesktop {
        PanelDesktop(
            takeKeys: { _ in self.keyTakings += 1 }, giveBackFocus: { self.givenBack },
            clickBegan: { self.clickBegan }, uptime: { self.uptime },
            watchClicks: { _, action in
                self.clickElsewhere = action
                return { self.clickElsewhere = nil }
            }, screens: { self.screens }, screenWithPointer: { self.pointer },
            reducesMotion: { true }, hasKeys: { _ in self.hasKeys },
            addWindow: { panel, window in
                // Nobody sees it, should the panel be on the screen.
                window.alphaValue = 0
                self.added.append(window.sharingType)
                self.addedPlaces.append(window.frame)
                panel.addChildWindow(window, ordered: .above)
            }, copy: { self.copied.append(($0.string as NSString).substring(with: $0.selectedRange)) },
            showInFinder: { self.shownInFinder += $0 }, openURL: { self.opened.append($0) },
            openSettings: { self.settingsAsked.append(self.controller.isOpen) },
            popUp: { self.menus.append(($0, $2.convert($1, to: nil))) }, menuWindows: { self.menuWindows },
            drag: { _, items, _, _ in self.drags.append(items) },
            center: center, workspace: workspace, locks: locks)
    }

    /// Saves each of `texts`, so the last is the first in the list, and opens the panel.
    func open(with texts: String...) async throws {
        for text in texts { try await harness.store.save(text) }
        controller.open()
        try #require(await waitUntil { self.model.hasLoaded })
    }

    /// Hands the panel a key as macOS does: one with Command first as a shortcut. False when nothing took it there.
    @discardableResult
    func press(
        _ characters: String, _ code: Int, _ modifiers: NSEvent.ModifierFlags = [], isARepeat: Bool = false,
        at time: TimeInterval = 0
    ) throws -> Bool {
        let event = try event(characters, code, modifiers, isARepeat: isARepeat, at: time)
        if modifiers.contains(.command) { return try panel.performKeyEquivalent(with: event) }
        try panel.sendEvent(event)
        return true
    }

    /// Hands it over as any event, which macOS does with a shortcut that nobody took. It is too late to wait.
    func send(_ characters: String, _ code: Int, _ modifiers: NSEvent.ModifierFlags) throws {
        try panel.sendEvent(event(characters, code, modifiers, at: uptime + 60))
    }

    func forgetDrags() { drags = [] }

    /// Waits until what the keys before this began is done. They begin it in a task, in turn, and this takes the same
    /// way with an action that a text doesn't have.
    func finishActions() async { for _ in 0..<3 { await model.perform(.refreshPreview) } }

    /// Hands the panel an event of the mouse at a point in the window.
    func mouse(_ type: NSEvent.EventType, _ place: CGPoint) throws {
        let event = NSEvent.mouseEvent(
            with: type, location: place, modifierFlags: [], timestamp: uptime, windowNumber: 0, context: nil,
            eventNumber: 0, clickCount: 1, pressure: 1)
        try panel.sendEvent(#require(event))
    }

    private func event(
        _ characters: String, _ code: Int, _ modifiers: NSEvent.ModifierFlags, isARepeat: Bool = false,
        at time: TimeInterval
    ) throws -> NSEvent {
        try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: time, windowNumber: 0,
                context: nil, characters: characters, charactersIgnoringModifiers: characters,
                isARepeat: isARepeat, keyCode: UInt16(code)))
    }
}
