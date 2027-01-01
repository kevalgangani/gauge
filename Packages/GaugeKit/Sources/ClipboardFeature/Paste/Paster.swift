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

    /// How long keys the user holds are waited for: a second, in short steps.
    private static let keyWait = (step: Duration.milliseconds(50), steps: 20)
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
            } else if let pressedAt, case let rest = mac.now().duration(to: pressedAt + Self.pause), rest > .zero {
                await mac.sleep(rest)
            } else {
                return
            }
        }
    }

    /// Says why something isn't done.
    func explain(_ notice: ClipboardNotice) { show(notice) }

    /// Puts `clips` on the clipboard, for the user to paste. Items that don't go there together are refused.
    func copy(_ clips: [Copied], plainText: Bool) -> Outcome {
        guard case .one(let forms, let urls) = join(clips, plainText: plainText), !forms.isEmpty || !urls.isEmpty
        else { return .refused }
        return write(forms, urls, of: clips) == nil ? .failed : .copied
    }

    /// Pastes `clips` into `app`, the one that was in front when the user chose them. When that can't be done they
    /// are only copied, and a notice says so. Items that don't go on the clipboard together are pasted one after
    /// another, or not touched. Close Gauge's own window first.
    func paste(_ clips: [Copied], plainText: Bool, into app: pid_t?) async -> Outcome {
        guard !isPasting else { return .refused }
        isPasting = true
        defer { isPasting = false }
        guard case .one(let forms, let urls) = join(clips, plainText: plainText) else {
            return await pasteEach(clips, plainText: plainText, into: app)
        }
        guard !forms.isEmpty || !urls.isEmpty else { return .refused }
        guard let count = write(forms, urls, of: clips) else { return .failed }
        return await pressPaste(count, into: app)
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
        if count == nil { show(.failed) }
        return count
    }

    // MARK: Pressing ⌘V

    /// Pastes what was just written, with this change count.
    private func pressPaste(_ count: Int, into app: pid_t?) async -> Outcome {
        if canPaste(into: app) {
            let areReleased = await keysAreReleased()
            guard mac.changeCount() == count else { return .stopped(done: 0) }
            if areReleased, canPaste(into: app), press() { return .pasted }
        }
        show(.copied)
        return .copied
    }

    /// Pastes a mix. Whatever can prevent it is looked at before the first item is written.
    private func pasteEach(_ clips: [Copied], plainText: Bool, into app: pid_t?) async -> Outcome {
        let before = mac.changeCount()
        guard canPaste(into: app), await keysAreReleased(), canPaste(into: app) else {
            show(mixRefusal)
            return .refused
        }
        // What was copied during the wait isn't lost.
        guard mac.changeCount() == before else { return .stopped(done: 0) }
        var (done, last) = (0, Int?.none)
        for run in ClipJoiner.runs(of: clips, plainText: plainText || settings.plainText) {
            guard case .one(let forms, let urls) = join(run.clips, plainText: plainText) else { continue }
            if let last {
                await mac.sleep(Self.pause)
                // Asked before writing, so what the user copied meanwhile isn't lost.
                guard await keysAreReleased(), canPaste(into: app), mac.changeCount() == last else {
                    return .stopped(done: done)
                }
            }
            guard let count = write(forms, urls, of: run.clips) else {
                return last == nil ? .failed : .stopped(done: done)
            }
            guard canPaste(into: app), mac.changeCount() == count, press() else {
                return .stopped(done: done)
            }
            (done, last) = (run.end, count)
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
    private func keysAreReleased() async -> Bool {
        for _ in 0..<Self.keyWait.steps {
            if !mac.modifiersAreDown() { return true }
            await mac.sleep(Self.keyWait.step)
        }
        return !mac.modifiersAreDown()
    }
}
