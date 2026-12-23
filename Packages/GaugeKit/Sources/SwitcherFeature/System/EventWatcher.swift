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
        var keyTap: CFMachPort?
        var scrollTap: CFMachPort?
        var runLoop: CFRunLoop?
        /// Whether keys are wanted. macOS can stop a tap by itself; this tells that from ours.
        var isWatching = false
    }

    private static let logger = Log.logger(category: "switcher")

    /// Both threads use it, each only for a moment.
    private let state: OSAllocatedUnfairLock<State>
    private let options: CGEventTapOptions
    private let onSignal: @Sendable (KeySignal) -> Void

    /// `onSignal` is called on the watching thread, in the order of the events. Tests that need a
    /// real tap use one that can only listen.
    init(
        table: ShortcutTable, options: CGEventTapOptions = .defaultTap,
        onSignal: @escaping @Sendable (KeySignal) -> Void
    ) {
        state = OSAllocatedUnfairLock(uncheckedState: State(keys: KeyRouter(table: table)))
        self.options = options
        self.onSignal = onSignal
    }

    // MARK: - Starting and stopping

    /// Registers with macOS, without watching yet. False without Accessibility permission.
    func start() -> Bool {
        guard state.withLockUnchecked({ $0.keyTap == nil }) else { return true }
        let keys: [CGEventType] = [.keyDown, .keyUp, .flagsChanged]
        guard let keyTap = tap(for: keys), let scrollTap = tap(for: [.scrollWheel]) else { return false }
        let sources = [keyTap, scrollTap].compactMap { CFMachPortCreateRunLoopSource(nil, $0, 0) }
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
        for tap in taps {
            CGEvent.tapEnable(tap: tap, enable: false)
            CFMachPortInvalidate(tap)
        }
        if let runLoop { CFRunLoopStop(runLoop) }
    }

    /// Starts or stops watching keys. While not watching, they go straight to the app in front.
    func setWatching(_ isWatching: Bool) {
        state.withLockUnchecked { state in
            state.isWatching = isWatching
            if !isWatching {
                state.keys.reset()
                state.scrolling = ScrollRouter()
            }
            Self.enable(state)
        }
    }

    /// Whether keys are being watched. If macOS has stopped it, as it does with a tap that answered
    /// too slowly once, it is started again; not while it is meant to be stopped.
    @discardableResult
    func revive() -> Bool {
        let signals = state.withLockUnchecked { state -> [KeySignal]? in
            guard state.isWatching, let tap = state.keyTap, CFMachPortIsValid(tap) else { return nil }
            guard !CGEvent.tapIsEnabled(tap: tap) else { return [] }
            Self.logger.notice("macOS stopped the watching of keys; starting it again")
            Self.enable(state)
            // A modifier let go of meanwhile went unnoticed.
            return state.keys.resume(modifiers: KeyModifiers(CGEventSource.flagsState(.hidSystemState)))
        }
        for signal in signals ?? [] { onSignal(signal) }
        return signals != nil
    }

    private static func enable(_ state: State) {
        if let tap = state.keyTap { CGEvent.tapEnable(tap: tap, enable: state.isWatching) }
        if let tap = state.scrollTap {
            CGEvent.tapEnable(tap: tap, enable: state.isWatching && state.scrolling.isWatching)
        }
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

    private func tap(for types: [CGEventType]) -> CFMachPort? {
        let mask = types.reduce(CGEventMask(0)) { $0 | 1 << $1.rawValue }
        let callback: CGEventTapCallBack = { _, type, event, watcher in
            guard let watcher else { return Unmanaged.passUnretained(event) }
            let isWithheld = Unmanaged<EventWatcher>.fromOpaque(watcher).takeUnretainedValue().handle(event, type)
            return isWithheld ? nil : Unmanaged.passUnretained(event)
        }
        let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap, place: .headInsertEventTap, options: options, eventsOfInterest: mask,
            callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque())
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        return tap
    }

    /// Answers whether to withhold `event`.
    private func handle(_ event: CGEvent, _ type: CGEventType) -> Bool {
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
