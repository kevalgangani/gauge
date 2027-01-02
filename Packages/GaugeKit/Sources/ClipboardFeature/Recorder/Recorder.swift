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
    private static let delay: Duration = .milliseconds(100)
    /// How often it looks again at a copy with nothing in it: some apps empty the clipboard first and write to it
    /// later, which is one change.
    private static let furtherLooks = 2

    /// A copy that is known and not saved.
    private struct Noted {
        let count: Int
        /// The app that was in front when it was noticed.
        let front: ClipSource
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
    @ObservationIgnored private var access = PasteboardAccess.allowed
    /// Whether Gauge could read while macOS said that it hadn't asked. Then it doesn't ask, until it says something
    /// else or Gauge quits.
    @ObservationIgnored private var isUnasked = false
    /// Why the store couldn't be opened the last time.
    @ObservationIgnored private(set) var openError: ClipStoreError?
    /// Whether the last try to save failed.
    @ObservationIgnored private var hasFailed = false
    /// The change count of what was dealt with.
    @ObservationIgnored private var lastCount = 0
    /// The change count of the copy that is being read or saved.
    @ObservationIgnored private var savingCount: Int?
    /// The copy to read next: one that came during a slow save, or one that was empty.
    @ObservationIgnored private var noted: Noted?
    /// The change count at which macOS was last made to ask.
    @ObservationIgnored private var askedCount = 0
    /// A new number each time it starts to save, so a copy from before a pause isn't saved after it.
    @ObservationIgnored private var session = 0
    @ObservationIgnored private var isWatching = false
    @ObservationIgnored private(set) var isOn = false
    /// Whether it was told once what the settings are.
    @ObservationIgnored private var hasStarted = false
    /// Whether Gauge quits, and nothing new begins.
    @ObservationIgnored var isEnding = false

    @ObservationIgnored private var ticker: (interval: TimeInterval, stop: () -> Void)?
    @ObservationIgnored var stopCleaningHourly: (() -> Void)?
    /// The copy that is being read or saved.
    @ObservationIgnored private(set) var saving: Task<Void, Never>?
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
    private var looksForAccess: Bool { isWatching || isOn && isLedToAccess }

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
    }

    /// Says what it does now, and looks as often as that takes.
    private func settle() {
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

    private func ask() {
        askedCount = mac.changeCount()
        if mac.readOneForm(mac.frontApp(), rules), mac.access() == .notAsked { isUnasked = true }
        lookForAccess()
    }

    private func lookForAccess() {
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

    // MARK: Saving

    private var rules: IgnoreRules {
        IgnoreRules(
            skipsPrivate: settings.skipsPrivate, apps: Set(settings.skippedApps), words: settings.skippedWords,
            secrets: settings.secrets)
    }

    /// Looks once, and saves what was copied since the last time. The timer calls it.
    func check() async {
        guard looksForAccess, !isEnding else { return }
        guard access == .allowed else {
            lookForAccess()
            if hasAsked, access == .notAsked, mac.changeCount() != askedCount { ask() }
            return
        }
        guard isWatching else { return }
        // By the time it is read, another app may be in front.
        guard saving == nil else { return noticeCopy() }
        let count = mac.changeCount()
        let known = noted.flatMap { $0.count == count ? $0 : nil }
        noted = nil
        guard known != nil || count != lastCount else { return }
        let copy = known ?? Noted(count: count, front: mac.frontApp(), clearings: store.clearingCount)
        savingCount = count
        let task = Task {
            await save(copy)
            saving = nil
            savingCount = nil
        }
        saving = task
        await task.value
        await waiting.finish()
    }

    /// Notes a copy the timer hasn't seen or can't have read yet, with the app in front and how often the history was
    /// cleared. Nothing is read.
    func noticeCopy() {
        guard isWatching, !isEnding, access == .allowed else { return }
        let count = mac.changeCount()
        if count != lastCount, count != savingCount, count != noted?.count {
            noted = Noted(count: count, front: mac.frontApp(), clearings: store.clearingCount)
        }
    }

    /// Reads `copy` and has it saved, unless another one takes its place before. That one is for the next look.
    private func save(_ copy: Noted) async {
        let session = session
        let front = copy.front
        func isCurrent() -> Bool { isWatching && self.session == session && mac.changeCount() == copy.count }
        await mac.sleep(Self.delay)
        guard isCurrent() else { return }
        access = currentAccess()
        guard access == .allowed else { return settle() }
        lastCount = copy.count
        let result = mac.read(front, rules)
        if result == .nothing, copy.looks < Self.furtherLooks {
            noted = copy
            noted?.looks += 1
        }
        guard case .copied(var copied) = result else { return }
        // A rewrite takes seconds, in which the next copies would be missed.
        giveWayToCopy()
        guard await open(), isCurrent(), let source = mac.source(front, rules) else { return }
        copied.source = source
        await waiting.add(copied) { [copied] size, hasWaited in
            // A rewrite may have begun meanwhile.
            if hasWaited { self.giveWayToCopy() }
            await self.store(copied, size: size, copiedAs: copy, in: session)
        }
    }

    /// Saves `copied` if it may be saved still: it may have waited for seconds. What was copied before the history was
    /// cleared or the recorder stopped isn't saved after that.
    private func store(_ copied: Copied, size: CGSize?, copiedAs copy: Noted, in session: Int) async {
        guard isWatching, self.session == session, mayStillSave(copied, copiedAs: copy) else { return }
        do {
            guard let clip = try await store.save(copied, size: size, ifClearedOnly: copy.clearings) else { return }
            hasFailed = false
            settle()
            if settings.playsSound { mac.playSound() }
            onSave?(clip)
            cleanAfterCopy()
        } catch {
            fail(error)
        }
    }

    /// Whether the rules, as they are now, still let `copied` be saved. Its app's marks are known only while it is on
    /// the clipboard.
    private func mayStillSave(_ copied: Copied, copiedAs copy: Noted) -> Bool {
        let (source, rules) = (copied.source, rules)
        guard !rules.skips(source), source.isOtherDevice || !rules.skips(copy.front) else { return false }
        return mac.source(copy.front, rules) != nil || mac.changeCount() != copy.count
    }

    /// Opens the store if it isn't open. Whether it is now.
    func open() async -> Bool {
        do {
            try await openStore()
            openError = nil
            return true
        } catch {
            openError = error as? ClipStoreError
            fail(error)
            return false
        }
    }

    private func fail(_ error: any Error) {
        // It has codes only.
        ClipFiles.logger.error("Couldn't save what was copied: \(String(describing: error), privacy: .public)")
        hasFailed = true
        settle()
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
