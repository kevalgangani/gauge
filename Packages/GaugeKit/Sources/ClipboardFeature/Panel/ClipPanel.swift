import AppKit
import Carbon.HIToolbox

/// The window of the history. It floats over everything, on every Space and over fullscreen apps, and gets the
/// keyboard while the app in front stays the active one.
final class ClipPanel: NSPanel {
    /// Gets each key before anything in the window or in Gauge's main menu, and says whether it took it.
    var onKey: (NSEvent) -> Bool = { _ in false }
    /// Gets each event of the left mouse button before the views, and says whether it took it.
    var onMouse: (NSEvent) -> Bool = { _ in false }
    /// Runs when a key or button is pressed, before anything else hears of it.
    var onPress: () -> Void = {}
    /// Runs when ⌘W is pressed.
    var onClose: () -> Void = {}

    /// How long what is typed waits for the search field, which gets the focus a moment after the window.
    private static let patience: TimeInterval = 1
    /// Until when, as events have the time.
    private var waitsUntil: TimeInterval = 0
    /// What was typed before the search field had the focus, and all keys after that.
    private var waiting: [NSEvent] = []
    /// The key that the window is handing to its views. One that none of them handles comes back as a shortcut.
    private var passing: NSEvent?

    init() {
        super.init(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .popUpMenu
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        animationBehavior = .none
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isExcludedFromWindowsMenu = true
        // Gauge is hardly ever the active app while it is open.
        allowsToolTipsWhenApplicationIsInactive = true
        // It can be used while Gauge waits for an answer in a panel of its own.
        worksWhenModal = true
        // Nobody sees it. VoiceOver says it.
        title = String(localized: "Clipboard", bundle: .module)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    /// Keys with Command come here first, and only then go to the main menu.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        // Everything here had it already. Sent to the views once more it would come back without end.
        if event === passing { return super.performKeyEquivalent(with: event) }
        if event.type == .keyDown { onPress() }
        if take(event) { return true }
        // Dialogs have such keys too.
        if super.performKeyEquivalent(with: event) { return true }
        guard event.type == .keyDown, event.modifierFlags.contains(.command) else { return false }
        switch PanelKeys.leftover(event) {
        case .menu: return false
        case .field: if isEditing { pass(event) }
        case .close: onClose()
        case .nothing: break
        }
        return true
    }

    override func sendEvent(_ event: NSEvent) {
        if [.keyDown, .leftMouseDown, .rightMouseDown].contains(event.type) { onPress() }
        switch event.type {
        case .keyDown: if !take(event) { pass(event) }
        case .leftMouseDown, .leftMouseDragged, .leftMouseUp: if !onMouse(event) { super.sendEvent(event) }
        default: super.sendEvent(event)
        }
    }

    /// Tells the views that the button that is down went up, far from all of them, so it is no click.
    func releaseMouse() {
        let event = NSEvent.mouseEvent(
            with: .leftMouseUp, location: CGPoint(x: -10_000, y: -10_000), modifierFlags: [],
            timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: windowNumber, context: nil, eventNumber: 0,
            clickCount: 1, pressure: 0)
        if let event { super.sendEvent(event) }
    }

    /// Hands a key to the view with the focus, and on from there.
    private func pass(_ event: NSEvent) {
        guard event !== passing else { return }
        // Another key can come before this returns, as in a menu that it opens.
        let before = passing
        passing = event
        defer { passing = before }
        super.sendEvent(event)
    }

    // MARK: Keys that come early

    /// From `uptime` on, for a moment, what is typed waits until a field has the focus. What waited before is dropped.
    func waitForField(from uptime: TimeInterval) {
        waiting = []
        waitsUntil = uptime + Self.patience
    }

    /// Drops what waits.
    func stopWaiting() { (waiting, waitsUntil) = ([], 0) }

    private func take(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown else { return false }
        let isEarly = event.timestamp < waitsUntil
        if !waiting.isEmpty {
            // Return is for what was typed before it. Escape is for nothing.
            if isEarly, Int(event.keyCode) != kVK_Escape {
                waiting.append(event)
                return true
            }
            waiting = []
        }
        if onKey(event) { return true }
        guard isEarly, !isEditing, event.isTyped else { return false }
        waiting = [event]
        return true
    }

    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        let isDone = super.makeFirstResponder(responder)
        // Once the field is done with it.
        if !waiting.isEmpty { Task { handWaitingOn() } }
        return isDone
    }

    private func handWaitingOn() {
        guard isEditing else { return }
        let events = waiting
        waiting = []
        for event in events where !performKeyEquivalent(with: event) {
            let isForMenu = event.modifierFlags.contains(.command)
            if !isForMenu || NSApplication.shared.mainMenu?.performKeyEquivalent(with: event) != true {
                sendEvent(event)
            }
        }
    }

    /// Whether a field has the keyboard.
    var isEditing: Bool { firstResponder is NSText }

    /// Whether an input method is writing in the field that is being edited.
    var isComposing: Bool { (firstResponder as? any NSTextInputClient)?.hasMarkedText() == true }

    /// Whether some text is selected in the field that is being edited.
    var hasSelectedText: Bool { ((firstResponder as? NSText)?.selectedRange.length ?? 0) > 0 }
}

extension NSEvent {
    /// Whether this key writes something, or begins to, as one for an accent does.
    fileprivate var isTyped: Bool {
        guard modifierFlags.isDisjoint(with: [.command, .control]) else { return false }
        guard let scalar = characters?.unicodeScalars.first else { return true }
        // macOS has numbers of its own for arrows and the like.
        return scalar.properties.generalCategory != .control && !(0xF700...0xF8FF).contains(scalar.value)
    }
}
