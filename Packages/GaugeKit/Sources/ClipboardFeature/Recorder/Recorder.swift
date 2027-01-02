import Foundation
import Observation

/// Saves what is copied, while the tool is on.
///
/// macOS doesn't announce copies, so a timer looks at a number that changes with each. Nothing else is read until it
/// does, and nothing at all while macOS would ask the user about it.
@MainActor
@Observable
final class Recorder {
    /// Whether it saves, and why not.
    enum Status: Equatable {
        case off, paused
        /// macOS doesn't let Gauge read what is copied.
        case needsAccess(PasteboardAccess)
        case saving
        /// The last copy couldn't be saved, as on a full disk. The next one is tried again.
        case cannotSave
    }

    /// How often it looks for a copy, and how late that may be.
    private static let watching = (interval: 0.5, tolerance: 0.1)
    /// The same while access is missing. Asking for that takes longer, and nobody waits for it.
    private static let waiting = (interval: 2.0, tolerance: 0.4)
    /// How long after a copy it is read: some apps mark it as private just after putting its text there.
    static let delay: Duration = .milliseconds(100)
    /// How often it looks again at a copy with nothing in it: some apps empty the clipboard first and write to it
    /// later, which is one change.
    static let furtherLooks = 2

    /// A copy that is known and not saved.
    struct Noted {
        let count: Int
        /// The app that was in front when it was noticed.
        let front: ClipSource
        /// When that was.
        let time: ContinuousClock.Instant
        /// How often the history had been cleared by then.
        let clearings: Int
        /// How often it was read.
        var looks = 0
    }

    private(set) var status = Status.off
    /// Whether the user wants macOS to ask, and it hasn't yet. See ``askOnce()``.
    private(set) var hasAsked = false
    /// Why the history couldn't be cleared, or only in part, when the user wanted it.
    /// ``ClipboardNotice/notCleared(_:)`` has the words. It is so until a clearing works, or Gauge quits.
    var failedClearing: ClearingFailure? { didSet { hidesFailedClearing = false } }
    var hasFailedToClear: Bool { failedClearing != nil }
    /// Whether the user put that away in the panel. It comes back with the next failure, also with the same one.
    var hidesFailedClearing = false
    private var isPausedNow = false

    /// Gets each item that was saved.
    @ObservationIgnored var onSave: ((Clip) -> Void)?
    /// Tells the user that the history couldn't be cleared.
    @ObservationIgnored var onFailedClearing: ((ClearingFailure) -> Void)?
    /// Gets each new ``status``.
    @ObservationIgnored var onStatusChange: ((Status) -> Void)?

    @ObservationIgnored let mac: Mac
    @ObservationIgnored let settings: ClipboardSettings
    @ObservationIgnored let store: ClipStore
    /// What was read and isn't saved yet.
    @ObservationIgnored let waiting: WaitingCopies

    /// What macOS said last, or that it lets Gauge read whatever it says.
    @ObservationIgnored private(set) var access = PasteboardAccess.allowed
    /// Whether Gauge could read while macOS said that it hadn't asked. Then it doesn't ask, until it says something
    /// else or Gauge quits.
    @ObservationIgnored private var isUnasked = false
    /// Why the store couldn't be opened the last time.
    @ObservationIgnored var openError: ClipStoreError?
    /// Whether the last try to save failed.
    @ObservationIgnored var hasFailed = false
    /// The change count of what was dealt with.
    @ObservationIgnored var lastCount = 0
    /// The copy that is to be read, or that may still turn out not to be saved.
    @ObservationIgnored var savingCopy: Noted?
    /// The copy to read next: one that came during a slow save, or one that was empty.
    @ObservationIgnored var noted: Noted?
    /// For a copy that Gauge is about to replace, see ``takeCopy()``.
    @ObservationIgnored var taking = Taking()
    /// What Gauge wrote last, see ``noteRead(_:of:)``.
    @ObservationIgnored var ownWrite: OwnWrite?
    /// The change counts of what other apps made of that.
    @ObservationIgnored var rewrites: [ClosedRange<Int>] = []
    /// The change count at which macOS was last made to ask.
    @ObservationIgnored private(set) var askedCount = 0
    /// A new number each time it starts to save, so a copy from before a pause isn't saved after it.
    @ObservationIgnored private(set) var session = 0
    @ObservationIgnored private(set) var isWatching = false
    @ObservationIgnored private(set) var isOn = false
    /// Whether it was told once what the settings are.
    @ObservationIgnored private var hasStarted = false
    /// Whether Gauge quits, and nothing new begins.
    @ObservationIgnored var isEnding = false

    @ObservationIgnored private var ticker: (interval: TimeInterval, stop: () -> Void)?
    @ObservationIgnored var stopCleaningHourly: (() -> Void)?
    /// The copy that is being read or saved.
    @ObservationIgnored var saving: Task<Void, Never>?
    /// The cleaning that was asked for last. It waits for those before.
    @ObservationIgnored var cleaning: Task<Void, Never>?
    /// The deletion the user asked for last. It waits for those before.
    @ObservationIgnored var clearing: Task<Void, any Error>?
    /// Waits to finish a clearing.
    @ObservationIgnored var finishing: Task<Void, Never>?
    /// Whether the store was opened only for a clearing while the tool was off, and is to be closed after it.
    @ObservationIgnored var closesStore = false

    /// Whether the panel is open, and no cleaning begins.
    @ObservationIgnored var holdsCleaning = false
    /// The cleaning that is to come after that, by whether it may rewrite the file; nil for none.
    @ObservationIgnored var heldCleaning: Bool?

    /// Views hear of a change once it is there, see `ObservationRegistrar.store`. The panel's messages are about it.
    nonisolated func withMutation<Member, Result>(
        keyPath: KeyPath<Recorder, Member>, _ change: () throws -> Result
    ) rethrows -> Result { try _$observationRegistrar.store(change, thenTellOf: keyPath, in: self) }

    init(mac: Mac, settings: ClipboardSettings, store: ClipStore, helper: PictureHelper) {
        waiting = WaitingCopies(helper: helper)
        self.mac = mac
        self.settings = settings
        self.store = store
        store.onLateClearing.withLock {
            $0.run = { [weak self] failure in
                Task(priority: .high) { @MainActor in self?.lateClearingEnded(failure) }
            }
        }
    }

    /// Whether the user paused it. That ends when the tool is turned off or Gauge quits.
    var isPaused: Bool {
        get { isPausedNow }
        set {
            guard newValue != isPausedNow else { return }
            // Whoever pauses it is done with that for now.
            if newValue { isLedToAccess = false }
            isPausedNow = newValue
            apply()
        }
    }

    /// Whether the user is being led to allowing it. Then it looks for that while it is paused too, and says what is
    /// missing. It still saves nothing.
    @ObservationIgnored var isLedToAccess = false {
        didSet {
            guard isLedToAccess != oldValue, isPausedNow, isOn, !isEnding else { return }
            if isLedToAccess { access = currentAccess() }
            settle()
        }
    }

    /// Whether it cares for access now.
    var looksForAccess: Bool { isWatching || isOn && isLedToAccess }

    // MARK: Starting and stopping

    /// Starts or stops to match the settings. What is on the clipboard at the start isn't saved.
    func apply() {
        guard !isEnding else { return }
        if !settings.isEnabled { isPausedNow = false }
        if settings.isEnabled != isOn {
            isOn = settings.isEnabled
            if isOn { startCleaning() } else { stopCleaning() }
        } else if !hasStarted {
            // Gauge may have ended in the middle of it.
            finishClearing()
        }
        hasStarted = true
        let watches = isOn && !isPausedNow
        if watches != isWatching {
            isWatching = watches
            ownWrite = nil
            if watches { start() }
        }
        settle()
    }

    private func start() {
        session += 1
        hasAsked = false
        hasFailed = false
        access = currentAccess()
        passOver()
    }

    /// What was copied until now isn't saved.
    private func passOver() {
        lastCount = mac.changeCount()
        noted = nil
        taking.finish(lastCount)
    }

    /// Says what it does now, and looks as often as that takes.
    func settle() {
        let now: Status =
            if !isOn {
                .off
            } else if isPausedNow, !isLedToAccess || access == .allowed {
                .paused
            } else if access != .allowed {
                .needsAccess(access)
            } else {
                hasFailed ? .cannotSave : .saving
            }
        schedule()
        guard now != status else { return }
        status = now
        onStatusChange?(now)
    }

    func schedule() {
        let wanted = !looksForAccess || isEnding ? nil : access == .allowed ? Self.watching : Self.waiting
        guard wanted?.interval != ticker?.interval else { return }
        ticker?.stop()
        ticker = wanted.map { wanted in
            let stop = mac.every(wanted.interval, wanted.tolerance) { [weak self] in Task { await self?.check() } }
            return (wanted.interval, stop)
        }
    }

    // MARK: Access

    func ask() {
        askedCount = mac.changeCount()
        if mac.readOneForm(mac.frontApp(), rules), mac.access() == .notAsked { isUnasked = true }
        lookForAccess()
    }

    func lookForAccess() {
        access = currentAccess()
        // What was copied until now was copied when nothing was saved.
        if access == .allowed { passOver() }
        if access != .notAsked { withdraw() }
        settle()
    }

    /// Whether macOS lets Gauge read, as it says now.
    func currentAccess() -> PasteboardAccess {
        let access = mac.access()
        if access != .notAsked { isUnasked = false }
        return isUnasked ? .allowed : access
    }

    /// Asks macOS again. Whether Gauge may read now.
    func refreshAccess() -> Bool {
        access = currentAccess()
        return access == .allowed
    }
}

extension Recorder {
    /// Reads the clipboard once, which makes macOS ask whether Gauge may. What was read isn't kept. When macOS asks
    /// nothing, as it may with an empty clipboard, the next copy is read as well, unless ``withdraw()`` comes before.
    func askOnce() {
        guard looksForAccess, access != .allowed, !hasAsked, !isEnding else { return }
        // What was known may be two seconds old, and there is to be one question.
        lookForAccess()
        guard access == .notAsked else { return }
        hasAsked = true
        ask()
    }

    /// The user no longer wants macOS to ask.
    func withdraw() { hasAsked = false }
}
