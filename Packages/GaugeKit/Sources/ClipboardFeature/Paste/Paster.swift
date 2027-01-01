import AppKit

/// Puts items of the history on the clipboard, and presses ⌘V in the app the user is in.
///
/// Whoever has a window of Gauge open, such as the panel, closes it before calling ``paste(_:plainText:into:)``.
/// While a window of Gauge has the keyboard, ⌘V would go there although another app is in front, so it isn't pressed.
@MainActor
final class Paster {
    /// What became of it.
    enum Outcome: Equatable {
        /// All of it was pasted.
        case pasted
        /// It is on the clipboard, and the user has to paste it.
        case copied
        /// Something came in between. The first `done` items were pasted.
        case stopped(done: Int)
        /// Nothing was done: the items don't go on the clipboard together, nothing is left of them, or something else
        /// is being pasted.
        case refused
        /// The clipboard didn't take it. What was there before may be gone.
        case failed
    }

    /// How long keys that the user holds are waited for, and what comes after that.
    enum KeyWait {
        /// A second. Then the items are only copied, for the user to paste.
        case short
        /// Until this time, which can move on meanwhile. Then nothing is put on the clipboard, and nothing said.
        case until(() -> ContinuousClock.Instant)
    }

    private static let keyWait = (step: Duration.milliseconds(50), most: Duration.seconds(1))
    /// How long after one item the next one is pasted. The app has to have read the first by then.
    private static let pause: Duration = .milliseconds(300)

    private let mac: Mac
    private let settings: ClipboardSettings
    private let show: (ClipboardNotice) -> Void
    private var isPasting = false {
        didSet {
            guard !isPasting else { return }
            let waiting = waiting
            self.waiting = []
            for next in waiting { next.resume() }
        }
    }
    /// Those who wait for the end of a paste.
    private var waiting: [CheckedContinuation<Void, Never>] = []
    /// When ⌘V was pressed last.
    private var pressedAt: ContinuousClock.Instant?
    /// How often it changed the clipboard.
    private var changes = 0
    /// The number of the last turn.
    var lastTurn = 0
    /// The number of the turn whose items were put on the clipboard last. Those begun before it come too late.
    var writtenTurn = 0
    /// The numbers of the pastes that were begun in the panel and aren't done.
    var panelPastes: Set<Int> = []

    /// `show` gets what the screen is to say when something couldn't be pasted.
    init(mac: Mac, settings: ClipboardSettings, show: @escaping (ClipboardNotice) -> Void) {
        self.mac = mac
        self.settings = settings
        self.show = show
    }

    /// Whether Gauge may press ⌘V now. It can be asked while the panel is open.
    var canPaste: Bool { settings.pastes && mac.hasAccessibility() && !mac.hasSecureInput() }

    /// A number that changes with each copy that isn't from here.
    var otherCopies: Int { mac.changeCount() - changes }

    /// Whether items of these kinds go on the clipboard together. Others are pasted one after another, if at all.
    func canCopy(_ kinds: [ClipKind], plainText: Bool) -> Bool {
        ClipJoiner.canJoin(kinds, plainText: plainText || settings.plainText)
    }

    /// Why items of these kinds can't be pasted now; nil when they can, or can at least be copied for the user to
    /// paste.
    func refusal(toPaste kinds: [ClipKind], plainText: Bool) -> ClipboardNotice? {
        canPaste || canCopy(kinds, plainText: plainText) ? nil : mixRefusal
    }

    private var mixRefusal: ClipboardNotice { mac.hasAccessibility() ? .notTogether : .needsAccessibility }

    /// Waits until nothing is being pasted, and the app in front had the time to read what was pasted last.
    func waitForLast() async {
        while !Task.isCancelled {
            if isPasting {
                await withCheckedContinuation { waiting.append($0) }
            } else if timeToRead > .zero {
                await mac.sleep(timeToRead)
            } else {
                return
            }
        }
    }

    /// How long the app in front may still need to read what was pasted last.
    private var timeToRead: Duration {
        pressedAt.map { mac.now().duration(to: $0 + Self.pause) } ?? .zero
    }

    /// Whether something could be pasted at once: nothing else is, and the user holds no key that changes ⌘V.
    var isReady: Bool { !isPasting && timeToRead <= .zero && !mac.modifiersAreDown() }

    /// Waits for that. False when the keys are held for too long, or the task is canceled.
    func waitUntilReady(_ wait: KeyWait) async -> Bool {
        repeat {
            await waitForLast()
            guard await keysAreReleased(wait), !Task.isCancelled else { return false }
        } while !isReady
        return true
    }

    /// Says why something isn't done, unless nobody wants it any more.
    func explain(_ notice: ClipboardNotice) {
        if !Task.isCancelled { show(notice) }
    }

    /// Puts `clips` on the clipboard, for the user to paste. Items that don't go there together are refused.
    func copy(_ clips: [Copied], plainText: Bool) -> Outcome {
        guard case .one(let forms, let urls) = join(clips, plainText: plainText), !forms.isEmpty || !urls.isEmpty
        else { return .refused }
        return write(forms, urls, of: clips) == nil ? .failed : .copied
    }

    /// Pastes `clips` into `app`, the one that was in front when the user chose them. When that can't be done they
    /// are only copied, and a notice says so. Items that don't go on the clipboard together are pasted one after
    /// another, or not touched. Close Gauge's own window first.
    ///
    /// What another app copies meanwhile stops nothing: the user asked for the paste.
    func paste(
        _ clips: [Copied], plainText: Bool, into app: pid_t?, waitingForKeys wait: KeyWait = .short
    ) async -> Outcome {
        guard !isPasting, !Task.isCancelled else { return .refused }
        isPasting = true
        defer { isPasting = false }
        guard case .one(let forms, let urls) = join(clips, plainText: plainText) else {
            return await pasteEach(clips, plainText: plainText, into: app, wait)
        }
        guard !forms.isEmpty || !urls.isEmpty else { return .refused }
        if canPaste(into: app) {
            let areReleased = await keysAreReleased(wait)
            guard !Task.isCancelled else { return .refused }
            if !areReleased, case .until = wait { return .stopped(done: 0) }
            if areReleased, canPaste(into: app) {
                let outcome = writeAndPress(forms, urls, of: clips)
                if outcome == .copied { explain(.copied) }
                return outcome
            }
        }
        guard write(forms, urls, of: clips) != nil else { return .failed }
        explain(.copied)
        return .copied
    }

    private func join(_ clips: [Copied], plainText: Bool) -> ClipJoiner.Result {
        ClipJoiner.join(
            clips, plainText: plainText || settings.plainText, separator: settings.separator,
            removesTracking: settings.removesTracking)
    }

    /// Writes what `clips` became, with the marks it needs, and returns the change count of it. When it isn't taken,
    /// a notice says so, and the answer is nil.
    private func write(_ forms: [ClipForm], _ urls: [URL], of clips: [Copied]) -> Int? {
        var marks = [ClipReader.ownType.rawValue]
        // Other apps that keep what is copied leave it alone then.
        if clips.contains(where: \.isSecret) { marks.append(IgnoreRules.concealedType) }
        let before = mac.changeCount()
        let count = mac.write(forms + marks.map { ClipForm(type: $0, data: Data()) }, urls)
        // One that failed has emptied the clipboard all the same.
        if count != nil || mac.changeCount() != before { changes += 1 }
        if count == nil { explain(.failed) }
        return count
    }

    // MARK: Pressing ⌘V

    /// Puts it on the clipboard and presses ⌘V at once, so nothing can come in between but a copy in that very
    /// moment. That one is replaced, once.
    private func writeAndPress(_ forms: [ClipForm], _ urls: [URL], of clips: [Copied]) -> Outcome {
        for _ in 0..<2 {
            guard let count = write(forms, urls, of: clips) else { return .failed }
            if mac.changeCount() == count { return press() ? .pasted : .copied }
        }
        explain(.failed)
        return .failed
    }

    /// Pastes a mix. Whatever can prevent it is looked at before the first item is written.
    private func pasteEach(
        _ clips: [Copied], plainText: Bool, into app: pid_t?, _ wait: KeyWait
    ) async -> Outcome {
        let couldPaste = canPaste(into: app)
        let areReleased = couldPaste ? await keysAreReleased(wait) : false
        guard !Task.isCancelled else { return .refused }
        if couldPaste, !areReleased, case .until = wait { return .stopped(done: 0) }
        guard areReleased, canPaste(into: app) else {
            explain(mixRefusal)
            return .refused
        }
        var done = 0
        for run in ClipJoiner.runs(of: clips, plainText: plainText || settings.plainText) {
            guard case .one(let forms, let urls) = join(run.clips, plainText: plainText) else { continue }
            if done > 0 {
                await mac.sleep(Self.pause)
                guard await keysAreReleased(wait), canPaste(into: app) else { return .stopped(done: done) }
            }
            switch writeAndPress(forms, urls, of: run.clips) {
            case .pasted: done = run.end
            case .failed where done == 0: return .failed
            default: return .stopped(done: done)
            }
        }
        return .pasted
    }

    private func press() -> Bool {
        guard mac.pressPaste() else { return false }
        pressedAt = mac.now()
        return true
    }

    /// Whether ⌘V would reach `app`, and not Gauge or an app the user has gone to since.
    private func canPaste(into app: pid_t?) -> Bool {
        guard let app, app != getpid(), !mac.hasKeyWindow(), !Task.isCancelled else { return false }
        return canPaste && mac.frontPID() == app
    }

    /// Waits until the user holds no modifier key: with one more, ⌘V does something else. False when that takes
    /// too long.
    private func keysAreReleased(_ wait: KeyWait) async -> Bool {
        let began = mac.now()
        while mac.modifiersAreDown() {
            let end =
                switch wait {
                case .short: began + Self.keyWait.most
                case .until(let end): end()
                }
            guard !Task.isCancelled, mac.now() < end else { return false }
            await mac.sleep(Self.keyWait.step)
        }
        return true
    }
}
