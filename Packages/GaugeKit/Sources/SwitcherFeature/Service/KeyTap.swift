import AppKit
import CoreGraphics
import GaugeCore
import OSLog

/// Something the key watcher saw that the switcher acts on.
enum KeyTapEvent: Sendable {
    case key(SwitcherKeyAction)
    /// A mouse button went down at a point, in screen coordinates with a top-left origin.
    case mouseDown(CGPoint, middle: Bool)
    /// The scroll wheel or trackpad moved; `continuous` for a trackpad.
    case scroll(delta: Double, continuous: Bool, momentum: Bool)
    /// A shortcut was recorded in Settings.
    case recorded(SwitcherShortcut)
    /// Esc ended recording without a shortcut.
    case recordingCancelled
}

/// Watches the keyboard for the switcher. The app uses ``KeyTap``; tests use a fake.
protocol KeyWatching: AnyObject {
    var isRunning: Bool { get }
    var currentMode: KeyTap.Mode { get }
    func set(shortcuts: SwitcherShortcuts)
    func set(mode: KeyTap.Mode)
    /// Starts watching; false when macOS refuses it (no Accessibility permission).
    func start() -> Bool
    func stop()
    /// Whether macOS still delivers keys, after turning a watcher it switched off back on.
    func keepAlive() -> Bool
}

/// Watches the keyboard on its own thread with an event tap, so typing never waits on the
/// main thread. It swallows the switcher's keys and hands everything else on untouched.
final class KeyTap: KeyWatching, @unchecked Sendable {
    /// What the tap is doing.
    enum Mode: Equatable, Sendable {
        case closed
        /// The switcher is open, started with `shortcut`.
        case open(SwitcherShortcut, queryIsEmpty: Bool)
        /// Settings is recording a new shortcut.
        case recording
    }

    private let lock = NSLock()
    private var mode = Mode.closed
    private var shortcuts: SwitcherShortcuts
    private var swallowedMiddleUp = false
    private var tap: CFMachPort?
    private var runLoop: CFRunLoop?
    private let handler: @Sendable (KeyTapEvent) -> Void

    private static let logger = Log.logger(category: "switcher")

    /// A tap that reports to `handler` on the main thread.
    init(shortcuts: SwitcherShortcuts, handler: @escaping @Sendable (KeyTapEvent) -> Void) {
        self.shortcuts = shortcuts
        self.handler = handler
    }

    var isRunning: Bool { lock.withLock { tap != nil } }

    func set(shortcuts: SwitcherShortcuts) { lock.withLock { self.shortcuts = shortcuts } }

    func set(mode: Mode) { lock.withLock { self.mode = mode } }

    var currentMode: Mode { lock.withLock { mode } }

    /// Starts the tap; false when macOS refuses it (no Accessibility permission).
    func start() -> Bool {
        guard !isRunning else { return true }
        let types: [CGEventType] = [
            .keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown, .otherMouseUp, .scrollWheel,
        ]
        let mask = types.reduce(CGEventMask(0)) { $0 | (1 << $1.rawValue) }
        let context = Unmanaged.passUnretained(self).toOpaque()
        guard
            let tap = CGEvent.tapCreate(
                tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
                callback: Self.callback, userInfo: context)
        else {
            Self.logger.notice("The switcher's key watcher was refused: no Accessibility permission")
            return false
        }
        lock.withLock { self.tap = tap }
        let ready = DispatchSemaphore(value: 0)
        let thread = Thread { [weak self] in
            guard let self, let tap = self.lock.withLock({ self.tap }) else {
                ready.signal()
                return
            }
            let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
            let loop = CFRunLoopGetCurrent()
            CFRunLoopAddSource(loop, source, .commonModes)
            self.lock.withLock { self.runLoop = loop }
            CGEvent.tapEnable(tap: tap, enable: true)
            ready.signal()
            // The callback holds `self` unretained; it only runs inside this loop.
            withExtendedLifetime(self) { CFRunLoopRun() }
        }
        thread.name = "Gauge switcher keys"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        return true
    }

    func stop() {
        let (tap, loop) = lock.withLock { () -> (CFMachPort?, CFRunLoop?) in
            defer {
                self.tap = nil
                self.runLoop = nil
                self.mode = .closed
            }
            return (self.tap, self.runLoop)
        }
        if let tap {
            CGEvent.tapEnable(tap: tap, enable: false)
            // A tap that is only turned off stays registered with macOS.
            CFMachPortInvalidate(tap)
        }
        if let loop { CFRunLoopStop(loop) }
    }

    func keepAlive() -> Bool {
        guard let tap = lock.withLock({ self.tap }), CFMachPortIsValid(tap) else { return false }
        if !CGEvent.tapIsEnabled(tap: tap) { CGEvent.tapEnable(tap: tap, enable: true) }
        return CGEvent.tapIsEnabled(tap: tap)
    }

    private static let callback: CGEventTapCallBack = { _, type, event, context in
        guard let context else { return Unmanaged.passUnretained(event) }
        let tap = Unmanaged<KeyTap>.fromOpaque(context).takeUnretainedValue()
        return tap.handle(type, event)
    }

    private func handle(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = lock.withLock({ self.tap }) { CGEvent.tapEnable(tap: tap, enable: true) }
            return Unmanaged.passUnretained(event)
        }
        // Keys typed by this app itself (a Space switch it presses) are never the switcher's.
        if event.getIntegerValueField(.eventSourceUnixProcessID) == Int64(getpid()) {
            return Unmanaged.passUnretained(event)
        }
        switch type {
        case .keyDown, .flagsChanged: return key(type, event)
        case .scrollWheel: return scroll(event)
        default: return mouse(type, event)
        }
    }

    private func key(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        let keyEvent = Self.keyEvent(type, event)
        let (mode, shortcuts) = lock.withLock { (self.mode, self.shortcuts) }
        switch mode {
        case .recording:
            return record(keyEvent)
        case .closed:
            let action = SwitcherKeys.whenClosed(keyEvent, shortcuts: shortcuts)
            guard case .open(let scope, _) = action else { return Unmanaged.passUnretained(event) }
            let session = Self.shortcut(for: scope, in: shortcuts)
            lock.withLock { self.mode = .open(session, queryIsEmpty: true) }
            send(.key(action))
            return nil
        case .open(let session, let queryIsEmpty):
            let action = SwitcherKeys.whenOpen(
                keyEvent, session: session, shortcuts: shortcuts, queryIsEmpty: queryIsEmpty)
            if action == .pass { return Unmanaged.passUnretained(event) }
            if case .type = action { lock.withLock { self.mode = .open(session, queryIsEmpty: false) } }
            if action == .commit || action == .cancel { lock.withLock { self.mode = .closed } }
            send(.key(action))
            // A released modifier still reaches the app, so it isn't left looking held.
            return type == .flagsChanged ? Unmanaged.passUnretained(event) : nil
        }
    }

    private func record(_ event: SwitcherKeyEvent) -> Unmanaged<CGEvent>? {
        guard event.kind == .keyDown else { return nil }
        if event.keyCode == SwitcherKeys.escape {
            lock.withLock { self.mode = .closed }
            send(.recordingCancelled)
            return nil
        }
        let needed: SwitcherShortcut.Modifiers = [.command, .option, .control]
        guard !event.modifiers.isDisjoint(with: needed) else {
            NSSound.beep()
            return nil
        }
        lock.withLock { self.mode = .closed }
        send(.recorded(SwitcherShortcut(keyCode: event.keyCode, modifiers: event.modifiers)))
        return nil
    }

    private func mouse(_ type: CGEventType, _ event: CGEvent) -> Unmanaged<CGEvent>? {
        guard case .open = currentMode else {
            return Unmanaged.passUnretained(event)
        }
        let middle = type == .otherMouseDown || type == .otherMouseUp
        if type == .otherMouseUp {
            let swallow = lock.withLock { () -> Bool in
                defer { swallowedMiddleUp = false }
                return swallowedMiddleUp
            }
            return swallow ? nil : Unmanaged.passUnretained(event)
        }
        send(.mouseDown(event.location, middle: middle))
        if middle {
            lock.withLock { swallowedMiddleUp = true }
            return nil
        }
        return Unmanaged.passUnretained(event)
    }

    private func scroll(_ event: CGEvent) -> Unmanaged<CGEvent>? {
        guard case .open = currentMode else { return Unmanaged.passUnretained(event) }
        let vertical = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1)
        let horizontal = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis2)
        let continuous = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
        let momentum = event.getIntegerValueField(.scrollWheelEventMomentumPhase) != 0
        let delta = abs(horizontal) > abs(vertical) ? horizontal : vertical
        send(.scroll(delta: delta, continuous: continuous, momentum: momentum))
        return nil
    }

    private func send(_ event: KeyTapEvent) {
        let handler = handler
        DispatchQueue.main.async { handler(event) }
    }

    private static func shortcut(for scope: SessionScope, in shortcuts: SwitcherShortcuts) -> SwitcherShortcut {
        switch scope {
        case .allApps: shortcuts.apps
        case .frontApp: shortcuts.windows
        case .allWindows: shortcuts.allWindows ?? shortcuts.apps
        }
    }

    private static func keyEvent(_ type: CGEventType, _ event: CGEvent) -> SwitcherKeyEvent {
        var length = 0
        var characters = [UniChar](repeating: 0, count: 8)
        event.keyboardGetUnicodeString(maxStringLength: 8, actualStringLength: &length, unicodeString: &characters)
        return SwitcherKeyEvent(
            kind: type == .keyDown ? .keyDown : .modifiers,
            keyCode: UInt16(event.getIntegerValueField(.keyboardEventKeycode)),
            modifiers: SwitcherShortcut.Modifiers(flags: event.flags),
            isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0,
            characters: String(utf16CodeUnits: characters, count: length))
    }
}
