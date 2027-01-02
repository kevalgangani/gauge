import AppKit

/// Puts items of the history on the clipboard, and presses ⌘V in the app the user is in.
///
/// Whoever has a window of Gauge open, such as the panel, closes it before calling ``paste(_:plainText:into:)``.
/// While a window of Gauge has the keyboard, ⌘V would go there although another app is in front, so it isn't pressed.
@MainActor
final class Paster {
    private static let keyWait = (step: Duration.milliseconds(50), most: Duration.seconds(1))
    /// How long after one item the next one is pasted. The app has to have read the first by then.
    private static let pause: Duration = .milliseconds(300)

    let mac: Mac
    private let settings: ClipboardSettings
    private let show: (ClipboardNotice) -> Void
    private let hide: () -> Void
    /// What was said last, and what is being looked for meanwhile, each time it is.
    private var said: (notice: ClipboardNotice?, searches: [ClipboardNotice]) = (nil, [])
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
    /// How often another app wrote anew what it had put there, as far as it saw that.
    var rewrites = 0
    /// The change count after its last write and when that was, until another app has written anew what it put there.
    var lastWrite: (count: Int, time: ContinuousClock.Instant)?
    /// How often it has put something on the clipboard that stayed there at first.
    private(set) var writes = 0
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

    /// A number that changes with each copy that isn't from here.
    var otherCopies: Int { mac.changeCount() - changes }

    /// Waits until nothing is being pasted, and the app in front had the time to read what was pasted last.
    func waitForLast() async {
        while !Task.isCancelled {
            if isPasting {
                await withCheckedContinuation { waiting.append($0) }
            } else if timeToRead > .zero {
                await mac.sleep(timeToRead)
                noteRewrite()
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

    /// Says that something is being looked for, which `notice` is about, until this was called with false as often as
    /// with true.
    func noteSearch(_ goesOn: Bool, _ notice: ClipboardNotice = .lookingForFiles) {
        if goesOn {
            said.searches.append(notice)
            if said.searches.count(where: { $0 == notice }) == 1 { explain(notice) }
        } else {
            said.searches.firstIndex(of: notice).map { _ = said.searches.remove(at: $0) }
            guard !said.searches.contains(notice), said.notice == notice else { return }
            if let other = said.searches.last { return explain(other) }
            said.notice = nil
            hide()
        }
    }

    /// Does `work`, and says with `notice` that it goes on once that takes longer than the user waits without a word.
    /// Gives what came of it, and whether that was said.
    func whileSaying<Value: Sendable>(
        _ notice: ClipboardNotice, _ work: () async -> Value
    ) async -> (value: Value, wasSaid: Bool) {
        var wasSaid = false
        let clock = Task {
            await mac.sleep(FileLookup.quietTime)
            guard !Task.isCancelled else { return }
            wasSaid = true
            noteSearch(true, notice)
        }
        let value = await work()
        clock.cancel()
        if wasSaid { noteSearch(false, notice) }
        return (value, wasSaid)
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
    /// What another app copies meanwhile stops nothing unless `checks` say so: the user asked for the paste.
    func paste(
        _ clips: [Copied], plainText: Bool, into app: pid_t?, waitingForKeys wait: KeyWait = .short,
        checks: Checks = Checks()
    ) async -> Outcome {
        guard !isPasting, !Task.isCancelled else { return .refused }
        isPasting = true
        defer { isPasting = false }
        let order = Order(plainText: plainText, app: app, wait: wait, checks: checks)
        guard let load = load(clips, plainText: plainText) else { return await pasteEach(clips, order) }
        guard !load.isEmpty else { return .refused }
        if let outcome = await writeAndPress(load, Array(clips.indices), order) {
            if outcome == .copied { explain(order.copied) }
            return outcome
        }
        guard !Task.isCancelled else { return .refused }
        guard checks.isWanted() else { return .overtaken }
        return gaveUpOnKeys(order) ? .stopped(done: 0) : await writeOnly(load, order)
    }

    /// Puts `load` on the clipboard, for the user to paste, and says so. A copy in that very moment is replaced, once.
    private func writeOnly(_ load: Load, _ order: Order) async -> Outcome {
        for _ in 0..<2 {
            await takeCopy()
            guard !Task.isCancelled else { return .refused }
            guard order.checks.isWanted() else { return .overtaken }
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
        let checks: Checks

        /// What is said when the user has to paste.
        var copied: ClipboardNotice { checks.leavesOut() ? .copiedInPart : .copied }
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
        noteRewrite()
        let before = mac.changeCount()
        let own = mac.write(load.forms + marks.map { ClipForm(type: $0, data: Data()) }, load.urls)
        let now = mac.changeCount()
        // One that failed has emptied the clipboard all the same.
        if own != nil || now != before { changes += 1 }
        if let own {
            guard now == own else { return .replaced }
            writes += 1
            lastWrite = (own, mac.now())
            return noted(now, .done)
        }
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
            guard order.checks.isWanted() else { return .overtaken }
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
                guard let latest = order.checks.latest else { return load }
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
            if timeToRead > .zero {
                await mac.sleep(timeToRead)
                noteRewrite()
            }
            let outcome = await writeAndPress(load, run.places, isFresh: done == 0, order)
            if outcome == .pasted {
                done = run.end
                continue
            }
            guard done == 0, outcome != .copied else { return .stopped(done: done) }
            return outcome ?? refuse(order)
        }
        return .pasted
    }

    /// What becomes of a mix of which nothing can be pasted now.
    private func refuse(_ order: Order) -> Outcome {
        guard !Task.isCancelled else { return .refused }
        guard order.checks.isWanted() else { return .overtaken }
        if gaveUpOnKeys(order) { return .stopped(done: 0) }
        explain(mixRefusal)
        return .refused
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

/// What can be pasted now.
extension Paster {
    /// Whether Gauge may press ⌘V now. It can be asked while the panel is open.
    var canPaste: Bool { settings.pastes && mac.hasAccessibility() && !mac.hasSecureInput() }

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
}
