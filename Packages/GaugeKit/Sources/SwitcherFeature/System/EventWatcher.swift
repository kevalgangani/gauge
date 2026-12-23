import CoreGraphics
import Foundation
import GaugeCore
import os

/// Watches the keyboard, and scrolling while the switcher is open, before any app sees them.
///
/// macOS holds each event back until the watching thread has answered, so that thread does
/// nothing else and never waits for the main one: typing stays quick even while Gauge is busy.
final class EventWatcher: @unchecked Sendable {
    private struct State {
        var keys: KeyRouter
        var scrolling = ScrollRouter()
        var keyTap: (any EventTapping)?
        var scrollTap: (any EventTapping)?
        var runLoop: CFRunLoop?
        /// Whether keys are wanted. macOS can stop a tap by itself; this tells that from ours.
        var isWatching = false
    }

    private static let logger = Log.logger(category: "switcher")

    /// Both threads use it, each only for a moment.
    private let state: OSAllocatedUnfairLock<State>
    private let makeTap: (EventWatcher, [CGEventType]) -> (any EventTapping)?
    private let onSignal: @Sendable (KeySignal) -> Void

    /// `onSignal` is called on the watching thread, in the order of the events. `makeTap` gives a
    /// tap for the kinds of events asked for, or nil when macOS doesn't allow one.
    init(
        table: ShortcutTable,
        makeTap: @escaping (EventWatcher, [CGEventType]) -> (any EventTapping)? = { $0.realTap(for: $1) },
        onSignal: @escaping @Sendable (KeySignal) -> Void
    ) {
        state = OSAllocatedUnfairLock(uncheckedState: State(keys: KeyRouter(table: table)))
        self.makeTap = makeTap
        self.onSignal = onSignal
    }

    // MARK: - Starting and stopping

    /// Registers with macOS, without watching yet. False when macOS doesn't allow it, as without
    /// Accessibility permission.
    func start() -> Bool {
        guard state.withLockUnchecked({ $0.keyTap == nil }) else { return true }
        guard let keyTap = makeTap(self, [.keyDown, .keyUp, .flagsChanged]) else { return false }
        guard let scrollTap = makeTap(self, [.scrollWheel]) else {
            keyTap.invalidate()
            return false
        }
        let sources = [keyTap, scrollTap].compactMap { $0.source() }
        state.withLockUnchecked {
            $0.keyTap = keyTap
            $0.scrollTap = scrollTap
        }
        nonisolated(unsafe) let unsafeSources = sources
        let isReady = DispatchSemaphore(value: 0)
        // The thread keeps this object alive until it ends, so a tap never calls into nothing.
        let thread = Thread { [self] in
            for source in unsafeSources { CFRunLoopAddSource(CFRunLoopGetCurrent(), source, .commonModes) }
            let runLoop = CFRunLoopGetCurrent()
            state.withLockUnchecked { $0.runLoop = runLoop }
            isReady.signal()
            CFRunLoopRun()
        }
        thread.name = "io.github.gauge.switcher.keys"
        thread.qualityOfService = .userInteractive
        thread.start()
        isReady.wait()
        return true
    }

    /// Stops, and takes both taps off macOS's list; one that is only turned off would stay there.
    func stop() {
        let (taps, runLoop) = state.withLockUnchecked { state in
            let ended = ([state.keyTap, state.scrollTap].compactMap { $0 }, state.runLoop)
            state.keyTap = nil
            state.scrollTap = nil
            state.runLoop = nil
            state.isWatching = false
            state.keys.reset()
            state.scrolling = ScrollRouter()
            return ended
        }
        for tap in taps { tap.invalidate() }
        if let runLoop { CFRunLoopStop(runLoop) }
    }

    /// Starts or stops watching keys. While not watching, they go straight to the app in front.
    /// False when it should start and macOS doesn't let it.
    @discardableResult
    func setWatching(_ isWatching: Bool) -> Bool {
        state.withLockUnchecked { state in
            state.isWatching = isWatching
            if !isWatching {
                state.keys.reset()
                state.scrolling = ScrollRouter()
            }
            Self.enable(state)
            return !isWatching || state.keyTap?.isEnabled == true
        }
    }

    /// Starts whatever macOS has stopped again, as it does with a tap that answered too slowly
    /// once; nothing while keys aren't meant to be watched. False when keys are meant to be and
    /// macOS doesn't let them, as once the permission has gone.
    @discardableResult
    func revive() -> Bool {
        let (signals, isWorking) = state.withLockUnchecked { state -> ([KeySignal], Bool) in
            guard state.isWatching else { return ([], true) }
            let hasKeys = state.keyTap?.isEnabled == true
            let hasScrolling = !state.scrolling.isWatching || state.scrollTap?.isEnabled == true
            guard !hasKeys || !hasScrolling else { return ([], true) }
            Self.logger.notice("macOS stopped the watching of \(hasKeys ? "scrolling" : "keys"); starting it again")
            Self.enable(state)
            guard !hasKeys else { return ([], true) }
            // A modifier let go of meanwhile went unnoticed.
            let signals = state.keys.resume(modifiers: KeyModifiers(CGEventSource.flagsState(.hidSystemState)))
            return (signals, state.keyTap?.isEnabled == true)
        }
        for signal in signals { onSignal(signal) }
        return isWorking
    }

    private static func enable(_ state: State) {
        state.keyTap?.setEnabled(state.isWatching)
        state.scrollTap?.setEnabled(state.isWatching && state.scrolling.isWatching)
    }

    // MARK: - From the main thread

    /// Uses `table` from the next key on.
    func use(_ table: ShortcutTable) {
        state.withLockUnchecked { $0.keys.table = table }
    }

    /// The switcher closed in another way than by letting go of the modifiers.
    func close(session: Int) {
        state.withLockUnchecked { state in
            state.keys.close(session: session)
            Self.syncScrolling(&state)
        }
    }

    func setRecording(_ isRecording: Bool) {
        state.withLockUnchecked { state in
            if isRecording { state.keys.startRecording() } else { state.keys.stopRecording() }
            Self.syncScrolling(&state)
        }
    }

    /// Watches scrolling exactly while a session is open, or a movement begun in one goes on.
    private static func syncScrolling(_ state: inout State) {
        let wasWatching = state.scrolling.isWatching
        if case .open(let session, _) = state.keys.mode {
            if state.scrolling.session != session { state.scrolling.open(session: session) }
        } else {
            state.scrolling.close()
        }
        if state.scrolling.isWatching != wasWatching { enable(state) }
    }

    // MARK: - On the watching thread

    /// A real tap that hands its events to this object. Tests use one that can only listen.
    func realTap(for types: [CGEventType], options: CGEventTapOptions = .defaultTap) -> EventTap? {
        let callback: CGEventTapCallBack = { _, type, event, watcher in
            guard let watcher else { return Unmanaged.passUnretained(event) }
            let isWithheld = Unmanaged<EventWatcher>.fromOpaque(watcher).takeUnretainedValue().handle(event, type)
            return isWithheld ? nil : Unmanaged.passUnretained(event)
        }
        return EventTap(
            for: types, options: options, callback: callback, context: Unmanaged.passUnretained(self).toOpaque())
    }

    /// Answers whether to withhold `event`.
    func handle(_ event: CGEvent, _ type: CGEventType) -> Bool {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            revive()
            return false
        }
        let decision = state.withLockUnchecked { state -> KeyRouter.Decision in
            guard state.isWatching else { return KeyRouter.Decision() }
            if type == .scrollWheel {
                let decision = state.scrolling.decide(ScrollEvent(event))
                if !state.scrolling.isWatching { Self.enable(state) }
                return decision
            }
            guard let key = KeyEvent(event, type) else { return KeyRouter.Decision() }
            let decision = state.keys.decide(key)
            Self.syncScrolling(&state)
            return decision
        }
        for signal in decision.signals { onSignal(signal) }
        return decision.isWithheld
    }
}

// MARK: - Reading events

extension KeyEvent {
    /// The bit in an event's flags for each modifier key, left and right apart, as numbered in
    /// `<IOKit/hidsystem/IOLLEvent.h>`. With them, letting go of one ⌘ while the other is down
    /// isn't taken for pressing it.
    private static let sideBits: [UInt16: UInt64] = [
        0x37: 0x08, 0x36: 0x10, 0x38: 0x02, 0x3C: 0x04, 0x3A: 0x20, 0x3D: 0x40, 0x3B: 0x01, 0x3E: 0x2000,
    ]
    /// Every such bit, to tell keyboards and programs that don't set them.
    private static let everySide = sideBits.values.reduce(0, |)
    private static let modifierKeys: [UInt16: KeyModifiers] = [
        0x37: .command, 0x36: .command, 0x38: .shift, 0x3C: .shift, 0x3A: .option, 0x3D: .option,
        0x3B: .control, 0x3E: .control,
    ]

    /// Nil for a key that is neither a modifier here nor one that is pressed: Caps Lock and fn.
    init?(_ event: CGEvent, _ type: CGEventType) {
        let keyCode = UInt16(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
        let modifiers = KeyModifiers(event.flags)
        let isOwn =
            event.getIntegerValueField(.eventSourceUnixProcessID) == Int64(ProcessInfo.processInfo.processIdentifier)
        let kind: Kind
        switch type {
        case .keyDown: kind = .pressed(isRepeat: event.getIntegerValueField(.keyboardEventAutorepeat) != 0)
        case .keyUp: kind = .released
        default:
            guard let modifier = Self.modifierKeys[keyCode], let side = Self.sideBits[keyCode] else { return nil }
            let sides = event.flags.rawValue & Self.everySide
            kind = .modifier(isDown: sides == 0 ? modifiers.contains(modifier) : sides & side != 0)
        }
        self.init(kind: kind, keyCode: keyCode, modifiers: modifiers, isOwn: isOwn)
    }
}

extension ScrollEvent {
    init(_ event: CGEvent) {
        horizontal = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis2)
        vertical = event.getDoubleValueField(.scrollWheelEventPointDeltaAxis1)
        isContinuous = event.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
        phase = Self.phase(CGScrollPhase(rawValue: UInt32(event.getIntegerValueField(.scrollWheelEventScrollPhase))))
        momentum = Self.phase(
            CGMomentumScrollPhase(rawValue: UInt32(event.getIntegerValueField(.scrollWheelEventMomentumPhase))))
        time = Double(event.timestamp) / Double(NSEC_PER_SEC)
    }

    private static func phase(_ phase: CGScrollPhase?) -> Phase {
        switch phase {
        case .began, .mayBegin: .began
        case .changed: .moved
        case .ended, .cancelled: .ended
        default: .none
        }
    }

    private static func phase(_ phase: CGMomentumScrollPhase?) -> Phase {
        switch phase {
        case .begin: .began
        case .continuous: .moved
        case .end: .ended
        default: .none
        }
    }
}
