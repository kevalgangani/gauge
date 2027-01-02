import Foundation

/// What a paste is asked, and what it tells.
extension Paster {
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
        /// It wasn't wanted any more, see ``Checks/isWanted``. Nothing was done.
        case overtaken
        /// The clipboard didn't take it. What was there before may be gone.
        case failed

        /// How many of `count` items it did.
        func done(of count: Int) -> Int {
            switch self {
            case .pasted, .copied: count
            case .stopped(let done): done
            case .refused, .overtaken, .failed: 0
            }
        }
    }

    /// How long keys that the user holds are waited for, and what comes after that.
    enum KeyWait {
        /// A second. Then the items are only copied, for the user to paste.
        case short
        /// Until this time, which can move on meanwhile. Then nothing is put on the clipboard, and nothing said.
        case until(() -> ContinuousClock.Instant)
    }

    /// What is asked while something is being pasted.
    struct Checks {
        /// Whether files among what was chosen aren't pasted, which the notice then says too.
        var leavesOut: () -> Bool = { false }
        /// Asked whenever something was waited for since the items were read. Gives what is left of those at these
        /// places.
        var latest: (([Int]) async -> [Copied])?
        /// Whether the user still wants it. Asked right before each write, in one step with that.
        var isWanted: () -> Bool = { true }
    }
}

/// What it tells the user.
extension Paster {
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
            said.notice = said.searches.last
            // Also in a task that was canceled: it is the other search that goes on, and this notice stays until then.
            if let other = said.notice { show(other) } else { hide() }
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
}
