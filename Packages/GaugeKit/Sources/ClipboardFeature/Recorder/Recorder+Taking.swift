import Foundation

/// Taking a copy that Gauge is about to replace on the clipboard. Nobody could read it after that, and the timer may
/// not have looked yet.
extension Recorder {
    /// What is known about it.
    struct Taking {
        /// The change count of the copy that was saved last, refused, or passed over.
        private var doneCount: Int?
        /// The change count of a copy that wasn't filled in time.
        var lateCount: Int?
        /// Saves the copy that was taken last, once those before are saved.
        var saving: Task<Void, Never>?
        /// How many were taken.
        var number = 0

        func isDone(_ count: Int) -> Bool { doneCount == count }

        /// Nothing is left to do for the copy with this change count.
        mutating func finish(_ count: Int) { doneCount = count }
    }

    /// How long an app has to fill an empty copy that Gauge is about to replace.
    static let takingTime: Duration = .milliseconds(500)
    /// How often it is looked at in that time.
    private static let step: Duration = .milliseconds(50)

    /// Whether there is a copy on the clipboard that would be lost if Gauge wrote to it now.
    var owesCopy: Bool {
        guard isWatching, access == .allowed, currentAccess() == .allowed else { return false }
        let count = mac.changeCount()
        return !taking.isDone(count) && taking.lateCount != count
    }

    /// Notes a copy the timer hasn't seen, with the time and the app in front. Nothing is read. The earlier that is
    /// done, the less ``takeCopy()`` has to wait.
    func noticeCopy() {
        guard owesCopy else { return }
        let count = mac.changeCount()
        if savingCopy?.count != count, noted?.count != count {
            noted = notice(count)
        }
    }

    /// Reads a copy that would be lost, by the same rules as any other, and saves it. To be called before Gauge writes
    /// to the clipboard. Like the timer it reads none that is younger than ``delay``, as its private mark may be
    /// missing. An empty one has ``takingTime`` to be filled, and is lost after that if Gauge writes. Nobody waits for
    /// the saving.
    ///
    /// False when others kept coming for as long as `clock` allows, and the last one couldn't be read, or when Gauge is
    /// quitting and nobody will save it. Gauge mustn't write then.
    @discardableResult
    func takeCopy(_ clock: PressClock = PressClock()) async -> Bool {
        guard owesCopy else { return true }
        let (session, began) = (session, mac.now())
        let end = began + clock.timeForCopies
        var empty: Duration = .zero
        defer { clock.addCopies(began.duration(to: mac.now()), empty: empty) }
        while owesCopy, session == self.session, !Task.isCancelled {
            guard !isEnding else {
                clock.giveUp()
                return false
            }
            noticeCopy()
            let count = mac.changeCount()
            guard let copy = [savingCopy, noted].compactMap({ $0 }).first(where: { $0.count == count }) else {
                return true
            }
            let age = copy.time.duration(to: mac.now())
            let isYoung = age < Self.delay
            if !isYoung {
                if take(copy) { continue }
                if max(began, copy.time) + Self.takingTime <= mac.now() {
                    taking.lateCount = count
                    ClipFiles.logger.notice("Gauge replaced an empty copy on the clipboard")
                    continue
                }
            }
            guard mac.now() < end else {
                clock.giveUp()
                return false
            }
            await mac.sleep(isYoung ? Self.delay - age : Self.step)
            if !isYoung { empty += Self.step }
        }
        return true
    }

    /// Reads `copy`. False when it is empty.
    private func take(_ copy: Noted) -> Bool {
        let result = mac.read(copy.front, rules)
        // An app that is slow to answer can have copied something else meanwhile.
        guard mac.changeCount() == copy.count else { return true }
        noteRead(result, of: copy)
        guard result != .nothing else { return false }
        passOver(copy.count)
        if case .copied(var copied) = result, let source = mac.source(copy.front, rules) {
            copied.source = source
            saveNext(copied, copiedAs: copy)
        }
        return true
    }

    /// Nothing is left to do for what is on the clipboard with this change count: it was taken, or Gauge wrote it.
    func passOver(_ count: Int) {
        (lastCount, noted) = (count, nil)
        taking.finish(count)
    }

    /// Saves `copied` after all that was copied before it. One that the timer hasn't read yet was replaced.
    private func saveNext(_ copied: Copied, copiedAs copy: Noted) {
        giveWayToCopy()
        let session = session
        taking.number += 1
        let number = taking.number
        taking.saving = Task { [before = [savingCopy == nil ? saving : nil, taking.saving]] in
            for task in before { await task?.value }
            if isWatching, session == self.session, await open() {
                await keep(copied, copiedAs: copy, in: session)
            }
            if taking.number == number { taking.saving = nil }
        }
    }
}
