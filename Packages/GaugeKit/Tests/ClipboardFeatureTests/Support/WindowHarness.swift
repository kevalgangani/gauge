import AppKit
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// The panel's window, which never shows, with a made-up desktop.
@MainActor
final class WindowHarness {
    static let first = PanelDesktop.Screen(id: 1, visible: CGRect(x: 0, y: 80, width: 1440, height: 790))
    static let second = PanelDesktop.Screen(id: 2, visible: CGRect(x: 1440, y: 0, width: 1920, height: 1055))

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
    private(set) var shownInFinder: [URL] = []
    private(set) var opened: [URL] = []

    var model: PanelModel { harness.model }
    var panel: ClipPanel { get throws { try #require(controller.panel) } }

    /// Runs `body` with a window that is closed.
    static func run(_ body: @MainActor (WindowHarness) async throws -> Void) async throws {
        try await PanelHarness.run { harness async throws in
            let window = WindowHarness(harness)
            try await body(window)
            window.controller.close()
        }
    }

    private init(_ harness: PanelHarness) {
        self.harness = harness
        controller = ClipPanelController(model: harness.model, desktop: PanelDesktop(takeKeys: { _ in }))
        controller = ClipPanelController(model: harness.model, desktop: desktop)
    }

    var desktop: PanelDesktop {
        PanelDesktop(
            takeKeys: { _ in self.keyTakings += 1 }, giveBackFocus: { self.givenBack },
            clickBegan: { self.clickBegan }, screens: { self.screens }, screenWithPointer: { self.pointer },
            reducesMotion: { true }, hasKeys: { _ in self.hasKeys },
            showInFinder: { self.shownInFinder += $0 }, openURL: { self.opened.append($0) },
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
        let event = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: time, windowNumber: 0,
                context: nil, characters: characters, charactersIgnoringModifiers: characters,
                isARepeat: isARepeat, keyCode: UInt16(code)))
        if modifiers.contains(.command) { return try panel.performKeyEquivalent(with: event) }
        try panel.sendEvent(event)
        return true
    }
}
