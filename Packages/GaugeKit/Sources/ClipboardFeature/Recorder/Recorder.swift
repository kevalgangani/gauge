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
    /// The same for cleaning.
    private static let hourly = (interval: 3_600.0, tolerance: 60.0)
    /// How long after a copy it is read: some apps mark it as private just after putting its text there.
    static let delay: Duration = .milliseconds(100)
    /// How often it looks again at a copy with nothing in it: some apps empty the clipboard first and write to it
    /// later, which is one change.
    private static let furtherLooks = 2

    /// A copy that is known and not saved.
    struct Noted {
        let count: Int
        /// The app that was in front when it was noticed.
        let front: ClipSource
        /// When that was.
        let time: ContinuousClock.Instant
        /// How often it was read.
        var looks = 0
    }

    private(set) var status = Status.off
    /// Whether the user wants macOS to ask, and it hasn't yet. See ``askOnce()``.
    private(set) var hasAsked = false
    private var isPausedNow = false

    /// Gets each item that was saved.
    @ObservationIgnored var onSave: ((Clip) -> Void)?
    /// Gets each new ``status``.
    @ObservationIgnored var onStatusChange: ((Status) -> Void)?

    @ObservationIgnored let mac: Mac
    @ObservationIgnored private let settings: ClipboardSettings
    @ObservationIgnored let store: ClipStore

    /// What macOS said last, or that it lets Gauge read whatever it says.
    @ObservationIgnored private(set) var access = PasteboardAccess.allowed
    /// Whether Gauge could read while macOS said that it hadn't asked. Then it doesn't ask, until it says something
    /// else or Gauge quits.
    @ObservationIgnored private var isUnasked = false
    /// Whether the last try to save failed.
    @ObservationIgnored private var hasFailed = false
    /// The change count of what was dealt with.
    @ObservationIgnored var lastCount = 0
    /// The copy that is to be read, or that may still turn out not to be saved.
    @ObservationIgnored private(set) var savingCopy: Noted?
    /// The copy to read next: one that came during a slow save, or one that was empty.
    @ObservationIgnored var noted: Noted?
    /// For a copy that Gauge is about to replace, see ``takeCopy()``.
    @ObservationIgnored var taking = Taking()
    /// The change count at which macOS was last made to ask.
    @ObservationIgnored private var askedCount = 0
    /// A new number each time it starts to save, so a copy from before a pause isn't saved after it.
    @ObservationIgnored private(set) var session = 0
    @ObservationIgnored private(set) var isWatching = false
    @ObservationIgnored private var isOn = false
    /// Whether Gauge quits, and nothing new begins.
    @ObservationIgnored private(set) var isEnding = false

    @ObservationIgnored private var ticker: (interval: TimeInterval, stop: () -> Void)?
    @ObservationIgnored private var stopCleaningHourly: (() -> Void)?
    /// The copy that is being read or saved.
    @ObservationIgnored private(set) var saving: Task<Void, Never>?
    /// The cleaning that was asked for last. It waits for those before.
    @ObservationIgnored private(set) var cleaning: Task<Void, Never>?

    /// Whether the panel is open, and no cleaning begins.
    @ObservationIgnored private var holdsCleaning = false
    /// The cleaning that is to come after that, by whether it may rewrite the file; nil for none.
    @ObservationIgnored private var heldCleaning: Bool?

    init(mac: Mac, settings: ClipboardSettings, store: ClipStore) {
        self.mac = mac
        self.settings = settings
        self.store = store
    }

    /// Whether the user paused it. That ends when the tool is turned off or Gauge quits.
    var isPaused: Bool {
        get { isPausedNow }
        set {
            guard newValue != isPausedNow else { return }
            isPausedNow = newValue
            apply()
        }
    }

    // MARK: Starting and stopping

    /// Starts or stops to match the settings. What is on the clipboard at the start isn't saved.
    func apply() {
        guard !isEnding else { return }
        if !settings.isEnabled { isPausedNow = false }
        if settings.isEnabled != isOn {
            isOn = settings.isEnabled
            if isOn { startCleaning() } else { stopCleaning() }
        }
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
        taking.finish(lastCount)
    }

    /// Says what it does now, and looks as often as that takes.
    private func settle() {
        let now: Status =
            if !isOn {
                .off
            } else if isPausedNow {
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

    private func schedule() {
        let wanted = !isWatching || isEnding ? nil : access == .allowed ? Self.watching : Self.waiting
        guard wanted?.interval != ticker?.interval else { return }
        ticker?.stop()
        ticker = wanted.map { wanted in
            let stop = mac.every(wanted.interval, wanted.tolerance) { [weak self] in Task { await self?.check() } }
            return (wanted.interval, stop)
        }
    }

    // MARK: Access

    /// Reads the clipboard once, which makes macOS ask whether Gauge may. What was read isn't kept. When macOS asks
    /// nothing, as it may with an empty clipboard, the next copy is read as well, unless ``withdraw()`` comes before.
    func askOnce() {
        guard isWatching, access != .allowed, !hasAsked, !isEnding else { return }
        // What was known may be two seconds old, and there is to be one question.
        lookForAccess()
        guard access == .notAsked else { return }
        hasAsked = true
        ask()
    }

    /// The user no longer wants macOS to ask.
    func withdraw() { hasAsked = false }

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

    func currentAccess() -> PasteboardAccess {
        let access = mac.access()
        if access != .notAsked { isUnasked = false }
        return isUnasked ? .allowed : access
    }

    // MARK: Saving

    var rules: IgnoreRules {
        IgnoreRules(
            skipsPrivate: settings.skipsPrivate, apps: Set(settings.skippedApps), words: settings.skippedWords,
            secrets: settings.secrets)
    }

    /// Looks once, and saves what was copied since the last time. The timer calls it.
    func check() async {
        guard isWatching, !isEnding else { return }
        guard access == .allowed else {
            lookForAccess()
            if hasAsked, access == .notAsked, mac.changeCount() != askedCount { ask() }
            return
        }
        let count = mac.changeCount()
        guard saving == nil, taking.saving == nil else {
            // By the time it is read, another app may be in front.
            if count != lastCount, count != savingCopy?.count, count != noted?.count {
                noted = Noted(count: count, front: mac.frontApp(), time: mac.now())
            }
            return
        }
        let known = noted.flatMap { $0.count == count ? $0 : nil }
        noted = nil
        guard known != nil || count != lastCount else { return }
        let copy = known ?? Noted(count: count, front: mac.frontApp(), time: mac.now())
        savingCopy = copy
        let task = Task {
            await save(copy)
            saving = nil
            savingCopy = nil
        }
        saving = task
        await task.value
    }

    /// Reads and saves `copy`, unless another one takes its place before. That one is for the next look.
    private func save(_ copy: Noted) async {
        let session = session
        let front = copy.front
        func isCurrent() -> Bool { isWatching && self.session == session && mac.changeCount() == copy.count }
        // Gauge may be about to replace it, and have taken it.
        func isWanted() -> Bool { isCurrent() && !taking.isDone(copy.count) }
        await mac.sleep(Self.delay)
        guard isWanted() else { return }
        access = currentAccess()
        guard access == .allowed else { return settle() }
        lastCount = copy.count
        let result = mac.read(front, rules)
        guard isWanted() else { return }
        if result == .nothing, copy.looks < Self.furtherLooks {
            noted = Noted(count: copy.count, front: front, time: copy.time, looks: copy.looks + 1)
            return
        }
        guard case .copied(var copied) = result else { return taking.finish(copy.count) }
        // A rewrite takes seconds, in which the next copies would be missed.
        store.interruptCleaning()
        let isOpen = await open()
        guard isWanted() else { return }
        taking.finish(copy.count)
        savingCopy = nil
        guard isOpen, let source = mac.source(front, rules) else { return }
        copied.source = source
        await keep(copied)
    }

    /// Saves what was read, and does all that comes with it. The store has to be open.
    func keep(_ copied: Copied) async {
        do {
            let clip = try await store.save(copied)
            hasFailed = false
            settle()
            if settings.playsSound { mac.playSound() }
            onSave?(clip)
            clean(mayRewrite: false)
        } catch {
            fail(error)
        }
    }

    /// Opens the store if it isn't open. Whether it is now.
    func open() async -> Bool {
        do {
            try await store.open()
            return true
        } catch {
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

/// Cleaning, and quitting.
extension Recorder {
    private func startCleaning() {
        clean(mayRewrite: true)
        stopCleaningHourly = mac.every(Self.hourly.interval, Self.hourly.tolerance) { [weak self] in
            self?.clean(mayRewrite: true)
        }
    }

    private func stopCleaning() {
        stopCleaningHourly?()
        stopCleaningHourly = nil
    }

    /// From now on no cleaning begins, also none that waits for the store already. For when the panel opens: the store
    /// does one thing after the other.
    func holdCleaning() {
        holdsCleaning = true
        store.interruptCleaning()
        cleaning?.cancel()
    }

    /// Cleaning may begin again, and does if it was to meanwhile.
    func resumeCleaning() {
        holdsCleaning = false
        guard let mayRewrite = heldCleaning else { return }
        heldCleaning = nil
        clean(mayRewrite: mayRewrite)
    }

    /// Deletes what is old or too much, once the cleanings before are done.
    private func clean(mayRewrite: Bool) {
        guard !holdsCleaning else {
            heldCleaning = mayRewrite || heldCleaning == true
            return
        }
        // From now on it gives way, also while it waits for its turn.
        let request = store.interrupter.request()
        cleaning = Task { [before = cleaning] in
            await withTaskCancellationHandler {
                await before?.value
            } onCancel: {
                before?.cancel()
            }
            guard isOn, !isEnding, await open(), isOn, !isEnding else { return }
            do {
                try await store.clean(
                    keepsFor: settings.keepsFor.seconds, limit: settings.sizeLimit.bytes, mayRewrite: mayRewrite,
                    since: request)
            } catch is CancellationError {
                // It comes below.
            } catch {
                ClipFiles.logger.error("Couldn't clean the history: \(String(describing: error), privacy: .public)")
            }
            // The panel opened before it began, or stopped its rewrite.
            if Task.isCancelled { clean(mayRewrite: mayRewrite) }
        }
    }

    // MARK: Quitting

    /// Ends all it does, and waits for the copy that is being saved. For when Gauge quits.
    func flush() async {
        isEnding = true
        // The store does one thing after the other, and writing its file anew can take seconds.
        store.interruptCleaning()
        schedule()
        stopCleaning()
        await saving?.value
        await taking.saving?.value
    }
}
