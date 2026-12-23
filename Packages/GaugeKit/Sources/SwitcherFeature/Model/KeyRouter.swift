import CoreGraphics
import Foundation

/// A keyboard event, reduced to what matters here.
struct KeyEvent: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case pressed(isRepeat: Bool)
        case released
        /// A modifier went down or up.
        case modifier(isDown: Bool)
    }

    let kind: Kind
    let keyCode: UInt16
    /// The modifiers down once this has happened.
    let modifiers: KeyModifiers
    /// Whether Gauge itself posted it.
    var isOwn = false
}

/// What the keys amount to, for the main thread to act on.
enum KeySignal: Equatable, Sendable {
    /// A shortcut was pressed: open the switcher, as session number `session`.
    case open(ShortcutTable.Match, session: Int)
    case press(KeyPress, session: Int)
    /// The modifiers were let go of: choose the marked entry.
    case letGo(session: Int)
    /// The switcher was scrolled by one entry.
    case scroll(forward: Bool, session: Int)
    /// Keys were pressed for a new shortcut.
    case recorded(SwitcherShortcut)
    /// Keys that can't be a shortcut were pressed.
    case recordingRefused
    case recordingEnded
}

/// Decides, for each key, whether it reaches the app in front and what it means for the switcher.
///
/// It runs on the thread that watches the keyboard, on which typing in every app waits. So it
/// only follows whether the switcher is open and by which modifiers, and leaves the rest to the
/// main thread.
struct KeyRouter: Sendable {
    enum Mode: Equatable, Sendable {
        case waiting
        case open(session: Int, held: KeyModifiers)
        /// The next keys are a new shortcut.
        case recording
    }

    var table: ShortcutTable
    private(set) var mode = Mode.waiting
    /// The keys whose press was withheld. Their repeats and release are too, even after the
    /// switcher has closed, or the app behind would see keys that were never pressed.
    private var withheld: Set<UInt16> = []
    private var sessions = 0

    init(table: ShortcutTable) {
        self.table = table
    }

    /// What to do about one event.
    struct Decision: Equatable, Sendable {
        var isWithheld = false
        var signals: [KeySignal] = []
    }

    mutating func decide(_ event: KeyEvent) -> Decision {
        guard !event.isOwn else { return Decision() }
        switch event.kind {
        case .released: return Decision(isWithheld: withheld.remove(event.keyCode) != nil)
        case .modifier(let isDown): return modifierChanged(event, isDown: isDown)
        case .pressed(let isRepeat):
            let signals = letGoIfMissed(event.modifiers)
            var decision = pressed(event, isRepeat: isRepeat)
            decision.signals.insert(contentsOf: signals, at: 0)
            return decision
        }
    }

    // MARK: - Keys

    private mutating func pressed(_ event: KeyEvent, isRepeat: Bool) -> Decision {
        if isRepeat {
            // Held since before the switcher opened: nothing for it, but nothing for the app
            // behind either while it is open.
            guard withheld.contains(event.keyCode) else { return Decision(isWithheld: mode != .waiting) }
        } else {
            withheld.remove(event.keyCode)
        }
        let press = KeyPress(keyCode: event.keyCode, modifiers: event.modifiers, isRepeat: isRepeat)
        var decision = Decision(isWithheld: true)
        switch mode {
        case .open(let session, _): decision.signals = [.press(press, session: session)]
        case .recording: if !isRepeat { decision.signals = [record(press)] }
        case .waiting:
            if isRepeat { return decision }
            guard let match = table.match(keyCode: press.keyCode, modifiers: press.modifiers),
                let held = table.shortcuts[match.slot]?.modifiers
            else { return Decision() }
            sessions += 1
            mode = .open(session: sessions, held: held)
            decision.signals = [.open(match, session: sessions)]
        }
        withheld.insert(event.keyCode)
        return decision
    }

    private mutating func record(_ press: KeyPress) -> KeySignal {
        if press.keyCode == KeyCode.escape {
            mode = .waiting
            return .recordingEnded
        }
        guard press.modifiers.canHoldSwitcherOpen else { return .recordingRefused }
        return .recorded(SwitcherShortcut(keyCode: press.keyCode, modifiers: press.modifiers))
    }

    // MARK: - Modifiers

    /// A modifier's release reaches the app behind, so it doesn't take it for still being down.
    private mutating func modifierChanged(_ event: KeyEvent, isDown: Bool) -> Decision {
        let isBusy = mode != .waiting
        return Decision(isWithheld: isDown && isBusy, signals: letGoIfMissed(event.modifiers))
    }

    /// Ends the session when a modifier that keeps it open is no longer down.
    private mutating func letGoIfMissed(_ modifiers: KeyModifiers) -> [KeySignal] {
        guard case .open(let session, let held) = mode, !modifiers.isSuperset(of: held) else { return [] }
        mode = .waiting
        return [.letGo(session: session)]
    }

    /// Catches up after events were missed, as when macOS stopped the watching for a moment:
    /// `modifiers` are those down now.
    mutating func resume(modifiers: KeyModifiers) -> [KeySignal] {
        letGoIfMissed(modifiers)
    }

    // MARK: - From the main thread

    /// The session has ended in another way than by letting go.
    mutating func close(session: Int) {
        if case .open(session, _) = mode { mode = .waiting }
    }

    /// Ends whatever is under way.
    mutating func reset() {
        mode = .waiting
    }

    mutating func startRecording() {
        mode = .recording
    }

    mutating func stopRecording() {
        if mode == .recording { mode = .waiting }
    }
}

/// Decides which scrolling reaches the window behind and which moves the mark.
struct ScrollRouter: Sendable {
    /// The open switcher's session, or nil while it is closed.
    private(set) var session: Int?
    /// Whether a movement begun over the open switcher may still go on. Its events are kept from
    /// the window behind to the last one, even after the switcher has closed.
    private(set) var isTrailing = false
    private var stepper = ScrollStepper()

    /// Whether scrolling needs watching at all.
    var isWatching: Bool { session != nil || isTrailing }

    mutating func open(session: Int) {
        self.session = session
        stepper = ScrollStepper()
        isTrailing = false
    }

    mutating func close() {
        session = nil
    }

    mutating func decide(_ event: ScrollEvent) -> KeyRouter.Decision {
        let belongsToEarlier =
            event.isContinuous && event.phase != .began
            && (event.phase != .none || event.momentum != .none)
        if let session {
            isTrailing = event.isContinuous && event.momentum != .ended && (event.phase != .none || belongsToEarlier)
            let step = stepper.step(for: event)
            let signals = step == 0 ? [] : [KeySignal.scroll(forward: step > 0, session: session)]
            return KeyRouter.Decision(isWithheld: true, signals: signals)
        }
        guard isTrailing, belongsToEarlier else {
            isTrailing = false
            return KeyRouter.Decision()
        }
        if event.momentum == .ended { isTrailing = false }
        return KeyRouter.Decision(isWithheld: true)
    }
}
