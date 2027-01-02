import AppKit
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// A Mac whose clipboard, permission and time the test sets.
@MainActor
final class MadeUpMac {
    /// A timer that runs.
    struct Ticker: Equatable {
        let interval: TimeInterval
        let tolerance: TimeInterval
    }

    var access = PasteboardAccess.allowed
    var app = ClipSource(bundleID: "com.example.front", name: "Front")
    private(set) var count = 10
    private var contents = ClipReader.Result.nothing
    /// Whether an app marked what is on the clipboard as private.
    var isMarked = false
    /// Whether it came from another device.
    var isRemote = false
    /// Happens while something is read.
    var whileReading: () -> Void = {}
    /// Happens when something was read, and before its marks are looked at again.
    var afterReading: () -> Void = {}
    /// Happens while one form is read, which makes macOS ask.
    var whileAsking: () -> Void = {}
    /// Whether that reading gets something.
    var givesOneForm = false
    /// How often that was done.
    private(set) var questions = 0
    /// Happens in place of waiting.
    var whileWaiting: (Duration) async -> Void = { _ in }

    /// The process in front.
    var front: pid_t?
    var hasAccessibility = true
    var hasSecureInput = false
    /// Whether a window of Gauge has the keyboard.
    var hasKeyWindow = false
    var keysAreDown = false
    /// Whether the clipboard takes what is written.
    var takesItems = true
    /// Whether ⌘V can be pressed.
    var pressesKeys = true
    /// Happen before ⌘V is pressed, and before something is written.
    var onPress: () -> Void = {}
    var onWrite: () -> Void = {}
    /// Happens between the emptying of the clipboard and the writing, which is then refused.
    var whileEmpty: (() -> Void)?
    /// Happens right after something was written.
    var afterWrite: () -> Void = {}
    /// Whether the time a disk has to answer passes at once. It doesn't pass at all otherwise, as files are looked for
    /// in real time.
    var passesDiskTime = false
    /// What was done to paste: "write", "released" when no key was held any more, and "press".
    var log: [String] = []
    /// What was put on the clipboard.
    private(set) var written: [(forms: [ClipForm], urls: [URL])] = []

    /// The app that was said to be in front at each reading.
    private(set) var reads: [ClipSource] = []
    private(set) var counts = 0
    private(set) var waits: [Duration] = []
    /// The time. It passes only while something waits.
    private(set) var time = ContinuousClock.now
    /// How often it was looked at.
    private var looks = 0
    private(set) var sounds = 0
    private(set) var settingsOpened = 0
    private var timers: [Int: (ticker: Ticker, action: @MainActor () -> Void)] = [:]
    private var lastTimer = 0

    var tickers: [Ticker] { timers.values.map(\.ticker) }

    /// Puts `text` on the clipboard.
    func copy(_ text: String) { copy(.copied(StoreHarness.copied(text))) }

    func copy(_ result: ClipReader.Result) {
        count += 1
        contents = result
        (isMarked, isRemote) = (false, false)
    }

    /// What another app makes of what Gauge wrote last: the same text without styles, or the same files.
    func rewrite() {
        guard let last = written.last else { return }
        if last.urls.isEmpty {
            let text = last.forms.first { $0.type == NSPasteboard.PasteboardType.string.rawValue }
            copy(text.map { String(bytes: $0.data, encoding: .utf8) ?? "" } ?? "")
        } else {
            copy(.copied(Copied(files: last.urls.map { ($0, Data($0.path.utf8)) }, source: app)))
        }
    }

    /// Writes what was copied only now, which doesn't change the count.
    func fill(_ text: String) { contents = .copied(StoreHarness.copied(text)) }

    /// Runs the timers with this interval once.
    func fire(_ interval: TimeInterval) {
        for timer in timers.values where timer.ticker.interval == interval { timer.action() }
    }

    var mac: Mac {
        Mac(
            access: { self.access },
            changeCount: {
                self.counts += 1
                return self.count
            },
            read: { self.read($0, $1) },
            readOneForm: { _, _ in
                self.questions += 1
                self.whileAsking()
                return self.givesOneForm
            },
            source: { self.source($0, $1) },
            frontApp: { self.app },
            openPasteboardSettings: { self.settingsOpened += 1 },
            playSound: { self.sounds += 1 },
            now: {
                // A real clock never gives the same time twice.
                self.looks += 1
                return self.time + .nanoseconds(self.looks)
            },
            sleep: { duration in
                if duration == FileLookup.step, !self.passesDiskTime {
                    try? await Task.sleep(for: .seconds(60))
                    return
                }
                // Without what passed while it was looked at.
                let duration = Duration.milliseconds((duration / .milliseconds(1)).rounded())
                self.time += duration
                self.waits.append(duration)
                guard self.isWithinLimit() else { return }
                await self.whileWaiting(duration)
            },
            every: { interval, tolerance, action in
                self.lastTimer += 1
                let id = self.lastTimer
                self.timers[id] = (Ticker(interval: interval, tolerance: tolerance), action)
                return { self.timers[id] = nil }
            },
            write: { self.write($0, $1) },
            frontPID: { self.front },
            hasAccessibility: { self.hasAccessibility },
            hasSecureInput: { self.hasSecureInput },
            hasKeyWindow: { self.hasKeyWindow },
            modifiersAreDown: {
                if !self.keysAreDown { self.log.append("released") }
                return self.keysAreDown
            },
            pressPaste: {
                self.onPress()
                self.log.append("press")
                return self.pressesKeys
            })
    }

    /// How often a test can wait. Made-up time takes none, so what waits without end would keep a processor busy until
    /// somebody notices.
    static let mostWaits = 20_000

    /// Fails the test once there are too many waits. Nothing happens in them any more, which mostly ends it. If not,
    /// all tests end.
    private func isWithinLimit() -> Bool {
        guard waits.count >= Self.mostWaits else { return true }
        if waits.count == Self.mostWaits { Issue.record("Something waits without end") }
        if waits.count >= 2 * Self.mostWaits { fatalError("Something waits without end, and a test can't end") }
        return false
    }

    private func read(_ front: ClipSource, _ rules: IgnoreRules) -> ClipReader.Result {
        reads.append(front)
        let (contents, count) = (contents, count)
        whileReading()
        defer { afterReading() }
        // As the real one does.
        return count == self.count && source(front, rules) != nil ? contents : .skipped
    }

    private func source(_ front: ClipSource, _ rules: IgnoreRules) -> ClipSource? {
        if isMarked, rules.skipsPrivate { return nil }
        if isRemote { return rules.savesOtherDevices ? ClipSource(isOtherDevice: true) : nil }
        return rules.skips(front) ? nil : front
    }

    private func write(_ forms: [ClipForm], _ urls: [URL]) -> Int? {
        onWrite()
        log.append("write")
        // It is emptied in any case.
        count += 1
        if let whileEmpty {
            whileEmpty()
            return nil
        }
        guard takesItems else { return nil }
        // The reader passes over what has Gauge's own mark.
        contents = .skipped
        (isMarked, isRemote) = (false, false)
        written.append((forms, urls))
        let own = count
        afterWrite()
        return own
    }
}

/// A recorder with a made-up Mac and a store in a temporary folder.
@MainActor
struct RecorderHarness {
    let mac = MadeUpMac()
    let settings = ClipboardSettings(defaults: TestDefaults().defaults)
    let store: StoreHarness
    let recorder: Recorder

    /// Runs `body` with a recorder that is on, unless `isOn` is false, and has looked once.
    static func run(
        isOn: Bool = true, access: PasteboardAccess = .allowed,
        helper: PictureHelper = PictureHelper(program: nil), _ body: @MainActor (RecorderHarness) async throws -> Void
    ) async throws {
        try await StoreHarness.run { @MainActor store in
            let harness = RecorderHarness(store, helper)
            harness.mac.access = access
            harness.settings.isEnabled = isOn
            harness.recorder.apply()
            try await body(harness)
            await harness.recorder.flush()
            await harness.recorder.cleaning?.value
        }
    }

    private init(_ store: StoreHarness, _ helper: PictureHelper) {
        self.store = store
        recorder = Recorder(mac: mac.mac, settings: settings, store: store.store, helper: helper)
    }

    /// Copies `text` and has the recorder look.
    func copy(_ text: String) async {
        store.wait(1)
        mac.copy(text)
        await recorder.check()
    }

    func list() async throws -> [String] { try await store.list() }
}
