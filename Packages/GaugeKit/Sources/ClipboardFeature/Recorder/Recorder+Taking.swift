import Foundation

/// Taking a copy that Gauge is about to replace on the clipboard. Nobody could read it after that, and the timer may
/// not have looked yet.
extension Recorder {
    /// What is known about it.
    struct Taking {
        /// The change count of the copy that was saved last, refused, or passed over.
        private var doneCount: Int?
        /// The change count of a copy that didn't come in time.
        var lateCount: Int?
        /// The reading of a copy, which the timer and a paste share: an app is asked once.
        var reading: (count: Int, task: Task<ClipReader.Result, Never>)?
        /// Saves the copy that was taken last, once those before are saved.
        var saving: Task<Void, Never>?
        /// How many were taken.
        var number = 0

        func isDone(_ count: Int) -> Bool { doneCount == count }

        /// Nothing is left to do for the copy with this change count.
        mutating func finish(_ count: Int) {
            doneCount = count
            if reading?.count == count { reading = nil }
        }
    }

    /// How long an app has to give a copy that Gauge is about to replace.
    static let takingTime: Duration = .milliseconds(500)
    /// How often an empty one is looked at in that time.
    private static let step: Duration = .milliseconds(50)

    /// Whether there is a copy on the clipboard that would be lost if Gauge wrote to it now.
    var owesCopy: Bool {
        guard isWatching, !isEnding, access == .allowed, currentAccess() == .allowed else { return false }
        let count = mac.changeCount()
        return !taking.isDone(count) && taking.lateCount != count
    }

    /// Reads such a copy at once, by the same rules as any other, and saves it. To be called before Gauge writes to
    /// the clipboard. It waits only for the reading, and for that at most ``takingTime``. A copy that hasn't come by
    /// then is lost if Gauge writes.
    func takeCopy() async {
        guard owesCopy, !Task.isCancelled else { return }
        let end = mac.now() + Self.takingTime
        let (waiting, isOver) = AsyncStream.makeStream(of: Void.self)
        let looking = Task {
            await look(until: end)
            isOver.finish()
        }
        let clock = Task { [mac] in
            await mac.sleep(Self.takingTime)
            isOver.finish()
        }
        for await _ in waiting {}
        clock.cancel()
        looking.cancel()
        guard owesCopy, !Task.isCancelled else { return }
        taking.lateCount = mac.changeCount()
        ClipFiles.logger.notice("A copy didn't come before Gauge wrote to the clipboard")
    }

    /// Notes that Gauge wrote what is on the clipboard with this change count.
    func passOver(_ count: Int) { taking.finish(count) }

    private func look(until end: ContinuousClock.Instant) async {
        let session = session
        while owesCopy, !Task.isCancelled, mac.now() < end {
            let count = mac.changeCount()
            let known = [savingCopy, noted].compactMap { $0 }.first { $0.count == count }
            let copy = known ?? Noted(count: count, front: mac.frontApp())
            let result = await read(copy)
            guard !Task.isCancelled, isWatching, session == self.session else { return }
            // There is a newer one, or the timer's look was faster.
            guard mac.changeCount() == count, !taking.isDone(count) else { continue }
            guard result != .nothing else {
                await mac.sleep(Self.step)
                continue
            }
            (lastCount, noted) = (count, nil)
            taking.finish(count)
            guard case .copied(var copied) = result, let source = mac.source(copy.front, rules) else { continue }
            copied.source = source
            saveNext(copied)
        }
    }

    /// Saves `copied` after all that was copied before it. What is still being read was replaced, and isn't saved.
    private func saveNext(_ copied: Copied) {
        store.interruptCleaning()
        let session = session
        taking.number += 1
        let number = taking.number
        taking.saving = Task { [before = [savingCopy == nil ? saving : nil, taking.saving]] in
            for task in before { await task?.value }
            if isWatching, session == self.session, await open() { await keep(copied) }
            if taking.number == number { taking.saving = nil }
        }
    }

    /// Reads `copy`, or waits for that if it is being read already. An empty one is read anew each time.
    func read(_ copy: Noted) async -> ClipReader.Result {
        if let reading = taking.reading, reading.count == copy.count { return await reading.task.value }
        let task = Task { [mac, rules] in
            if let readAside = mac.readAside { return await readAside(copy.front, rules) }
            return mac.read(copy.front, rules)
        }
        taking.reading = (copy.count, task)
        let result = await task.value
        if result == .nothing, taking.reading?.task == task { taking.reading = nil }
        return result
    }
}
