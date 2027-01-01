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
    private let hide: () -> Void
    /// What was said last, and how many wait for files meanwhile.
    private var said: (notice: ClipboardNotice?, searches: Int) = (nil, 0)
    /// Saves what other apps copy, and is asked before Gauge replaces it.
    weak var recorder: Recorder?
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

    /// `show` gets what the screen is to say when something couldn't be pasted, and `hide` takes it away before its
    /// time.
    init(
        mac: Mac, settings: ClipboardSettings, show: @escaping (ClipboardNotice) -> Void,
        hide: @escaping () -> Void = {}
    ) {
        (self.mac, self.settings, self.show, self.hide) = (mac, settings, show, hide)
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

    /// Whether something could be pasted at once: nothing else is, the user holds no key that changes ⌘V, and no copy
    /// would be lost.
    var isReady: Bool {
        !isPasting && timeToRead <= .zero && !mac.modifiersAreDown() && recorder?.owesCopy != true
    }

    /// Whether something else is being pasted or read, or a copy would be lost.
    var hasToWait: Bool { isPasting || timeToRead > .zero || recorder?.owesCopy == true }

    /// Waits for that. False when the keys are held for too long, or the task is canceled.
    func waitUntilReady(_ wait: KeyWait) async -> Bool {
        repeat {
            await waitForLast()
            guard await keysAreReleased(wait) != nil, !Task.isCancelled else { return false }
            await takeCopy()
        } while !isReady
        return true
    }

    /// Says why something isn't done, unless nobody wants it any more.
    func explain(_ notice: ClipboardNotice) {
        guard !Task.isCancelled else { return }
        said.notice = notice
        show(notice)
    }

    /// Says that files are being looked for, until this was called with false as often as with true.
    func noteSearch(_ goesOn: Bool) {
        said.searches += goesOn ? 1 : -1
        if goesOn, said.searches == 1 {
            explain(.lookingForFiles)
        } else if said.searches == 0, said.notice == .lookingForFiles {
            said.notice = nil
            hide()
        }
    }

    /// Puts `clips` on the clipboard, for the user to paste. Items that don't go there together are refused.
    func copy(_ clips: [Copied], plainText: Bool) -> Outcome {
        guard let load = load(clips, plainText: plainText), !load.isEmpty else { return .refused }
        guard write(load) == .failed else { return .copied }
        explain(.failed)
        return .failed
    }

    /// Has the recorder take a copy that it hasn't dealt with and that Gauge is about to replace.
    func takeCopy() async { await recorder?.takeCopy() }

    /// Pastes `clips` into `app`, the one that was in front when the user chose them. When that can't be done they
    /// are only copied, and a notice says so. Items that don't go on the clipboard together are pasted one after
    /// another, or not touched. Close Gauge's own window first.
    ///
    /// What another app copies meanwhile stops nothing: the user asked for the paste. `latest` is asked whenever
    /// something was waited for since `clips` were read, and gives what is left of those at these places. `leavesOut`
    /// tells whether files among what was chosen aren't pasted, which the notice then says too.
    func paste(
        _ clips: [Copied], plainText: Bool, into app: pid_t?, waitingForKeys wait: KeyWait = .short,
        leavesOut: @escaping () -> Bool = { false }, latest: (([Int]) async -> [Copied])? = nil
    ) async -> Outcome {
        guard !isPasting, !Task.isCancelled else { return .refused }
        isPasting = true
        defer { isPasting = false }
        let order = Order(plainText: plainText, app: app, wait: wait, leavesOut: leavesOut, latest: latest)
        guard let load = load(clips, plainText: plainText) else { return await pasteEach(clips, order) }
        guard !load.isEmpty else { return .refused }
        if let outcome = await writeAndPress(load, Array(clips.indices), order) {
            if outcome == .copied { explain(order.copied) }
            return outcome
        }
        guard !Task.isCancelled else { return .refused }
        return gaveUpOnKeys(order) ? .stopped(done: 0) : await writeOnly(load, order)
    }

    /// Puts `load` on the clipboard, for the user to paste, and says so. A copy in that very moment is replaced, once.
    private func writeOnly(_ load: Load, _ order: Order) async -> Outcome {
        for _ in 0..<2 {
            await takeCopy()
            guard !Task.isCancelled else { return .refused }
            switch write(load) {
            case .done:
                explain(order.copied)
                return .copied
            case .replaced: continue
            case .failed: break
            }
            break
        }
        explain(.failed)
        return .failed
    }

    // MARK: Writing

    /// What was asked for, beside the items.
    private struct Order {
        let plainText: Bool
        let app: pid_t?
        let wait: KeyWait
        let leavesOut: () -> Bool
        let latest: (([Int]) async -> [Copied])?

        /// What is said when the user has to paste.
        var copied: ClipboardNotice { leavesOut() ? .copiedInPart : .copied }
    }

    /// What the clipboard gets for some items.
    private struct Load {
        let forms: [ClipForm]
        let urls: [URL]
        let isSecret: Bool

        var isEmpty: Bool { forms.isEmpty && urls.isEmpty }
    }

    /// What became of it there.
    private enum Written {
        case done
        /// Another app copied something in that moment, and that is on the clipboard.
        case replaced
        /// The clipboard didn't take it.
        case failed
    }

    /// Nil when `clips` don't go on the clipboard together.
    private func load(_ clips: [Copied], plainText: Bool) -> Load? {
        let result = ClipJoiner.join(
            clips, plainText: plainText || settings.plainText, separator: settings.separator,
            removesTracking: settings.removesTracking)
        guard case .one(let forms, let urls) = result else { return nil }
        return Load(forms: forms, urls: urls, isSecret: clips.contains(where: \.isSecret))
    }

    /// Writes `load` with the marks it needs.
    private func write(_ load: Load) -> Written {
        var marks = [ClipReader.ownType.rawValue]
        // Other apps that keep what is copied leave it alone then.
        if load.isSecret { marks.append(IgnoreRules.concealedType) }
        let before = mac.changeCount()
        let own = mac.write(load.forms + marks.map { ClipForm(type: $0, data: Data()) }, load.urls)
        let now = mac.changeCount()
        // One that failed has emptied the clipboard all the same.
        if own != nil || now != before { changes += 1 }
        if let own { return now == own ? noted(now, .done) : .replaced }
        return now > before + 1 ? .replaced : noted(now, .failed)
    }

    /// Nothing that Gauge wrote has to be taken before the next write.
    private func noted(_ count: Int, _ written: Written) -> Written {
        recorder?.passOver(count)
        return written
    }

    // MARK: Pressing ⌘V

    /// Puts `load` on the clipboard and presses ⌘V at once, so nothing can come in between but a copy in that very
    /// moment. That one is replaced, once. `places` are those of its items among all. Nil when ⌘V can't be pressed;
    /// nothing was written then, or it was replaced.
    private func writeAndPress(_ load: Load, _ places: [Int], isFresh: Bool = true, _ order: Order) async -> Outcome? {
        var fresh = isFresh ? load : nil
        for _ in 0..<2 {
            guard let load = await ready(load, places, &fresh, order) else { return nil }
            // All of it was taken out.
            guard !load.isEmpty else { return .pasted }
            switch write(load) {
            case .done: return press() ? .pasted : .copied
            case .replaced: fresh = nil
            case .failed:
                explain(.failed)
                return .failed
            }
        }
        explain(.failed)
        return .failed
    }

    /// Waits until ⌘V would do what it should and no copy would be lost, and gives what to write then, at once. Nil
    /// when that can't be. `fresh` is `load` as long as nothing was waited for since its items were read.
    private func ready(_ load: Load, _ places: [Int], _ fresh: inout Load?, _ order: Order) async -> Load? {
        while canPaste(into: order.app) {
            guard let hasWaited = await keysAreReleased(order.wait), canPaste(into: order.app) else { return nil }
            if hasWaited { fresh = nil }
            if recorder?.owesCopy == true {
                await takeCopy()
                fresh = nil
            } else if let fresh {
                return fresh
            } else {
                // Without it, the items are what they were.
                guard let latest = order.latest else { return load }
                // Waiting for the store is waiting too.
                let clips = await latest(places)
                guard let load = self.load(clips, plainText: order.plainText) else { return nil }
                if canPaste(into: order.app), !mac.modifiersAreDown(), recorder?.owesCopy != true { return load }
            }
        }
        return nil
    }

    /// Whether only keys that the user held for too long kept a press from being done, and nothing is to be said.
    private func gaveUpOnKeys(_ order: Order) -> Bool {
        guard case .until = order.wait else { return false }
        return canPaste(into: order.app)
    }

    /// Pastes a mix. Whatever can prevent it is looked at before the first item is written.
    private func pasteEach(_ clips: [Copied], _ order: Order) async -> Outcome {
        var done = 0
        for run in ClipJoiner.runs(of: clips, plainText: order.plainText || settings.plainText) {
            guard let load = load(run.clips, plainText: order.plainText) else { continue }
            if timeToRead > .zero { await mac.sleep(timeToRead) }
            switch await writeAndPress(load, run.places, isFresh: done == 0, order) {
            case .pasted: done = run.end
            case .failed where done == 0: return .failed
            case nil where done == 0:
                guard !Task.isCancelled else { return .refused }
                if gaveUpOnKeys(order) { return .stopped(done: 0) }
                explain(mixRefusal)
                return .refused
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

    /// Waits until the user holds no modifier key: with one more, ⌘V does something else. Gives whether it
    /// had to wait, or nil when that takes too long.
    private func keysAreReleased(_ wait: KeyWait) async -> Bool? {
        let began = mac.now()
        var hasWaited = false
        while mac.modifiersAreDown() {
            let end =
                switch wait {
                case .short: began + Self.keyWait.most
                case .until(let end): end()
                }
            guard !Task.isCancelled, mac.now() < end else { return nil }
            recorder?.noticeCopy()
            await mac.sleep(Self.keyWait.step)
            hasWaited = true
        }
        return hasWaited
    }
}
