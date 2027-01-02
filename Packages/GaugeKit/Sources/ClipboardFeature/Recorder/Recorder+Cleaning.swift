import Foundation
import SQLiteKit

/// Cleaning, clearing, and quitting.
///
/// Rewriting the history's file can take seconds, in which the store answers nobody. So it gives way, and is done
/// later: what the user cleared soon, whether or not the tool is on, and anything else with the hourly cleaning.
extension Recorder {
    /// How often it cleans, and how late that may be.
    private static let hourly = (interval: 3_600.0, tolerance: 60.0)
    /// How long after a copy a clearing that gave way goes on. Another copy puts it off again.
    private static let quiet: Duration = .seconds(10)
    /// After how many seconds it no longer waits for that, but goes on right after a copy.
    private static let soonAfter: TimeInterval = 300
    /// After how many seconds it no longer gives way to copies.
    private static let firmAfter: TimeInterval = 600

    func startCleaning() {
        clean(mayRewrite: true)
        stopCleaningHourly = mac.every(Self.hourly.interval, Self.hourly.tolerance) { [weak self] in
            self?.clean(mayRewrite: true)
        }
    }

    func stopCleaning() {
        stopCleaningHourly?()
        stopCleaningHourly = nil
        // A cleaning that would have done it no longer begins.
        finishClearing()
    }

    // MARK: Giving way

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
        if let mayRewrite = heldCleaning {
            heldCleaning = nil
            clean(mayRewrite: mayRewrite)
        }
        finishClearing()
    }

    /// Stops a rewrite of the history's file, so the store can answer. If the user's clearing isn't finished then, it
    /// goes on a while after the last of these calls.
    func giveWay() {
        store.interruptCleaning()
        finishAfterQuiet()
    }

    /// The same for a copy that is to be saved. Someone who copies all the time would put a clearing off for good, so
    /// after a while that comes first, and the copy waits for it.
    func giveWayToCopy() {
        if store.clearingAge ?? 0 < Self.firmAfter { store.interruptCleaning() }
        finishAfterQuiet()
    }

    /// Cleans after a copy was saved. That rewrites the file only for a clearing that was put off for long.
    func cleanAfterCopy() {
        clean(mayRewrite: false)
        if store.clearingAge ?? 0 >= Self.soonAfter { finishClearing() }
    }

    // MARK: Clearing

    /// Deletes the whole history but what is pinned or in a collection, for the user, whether or not the tool is on.
    /// Returns when it is deleted. When it couldn't be, or only in part, it says so and throws. What is left in the
    /// file goes after that.
    func clearHistory() async throws {
        guard !isEnding else { throw CancellationError() }
        // The user waits for this, and it ends with a rewrite too.
        store.interruptCleaning()
        // What is copied from now on is saved, and what waits to be saved goes with the rest. So does a copy that the
        // timer hasn't seen yet.
        noticeCopy()
        let number = store.countClearing()
        let task = Task(priority: .high) { [before = clearing] in
            // The store is asked before anything else, as what is copied from now on isn't to be cleared. Only then it
            // waits for the clearing before, for those who wait for both.
            let (wasOpen, result) = await store.openAndClear(number)
            if !wasOpen { closesStore = !isOn }
            _ = await before?.result
            do {
                try result.get()
                failedClearing = nil
            } catch {
                sayNotCleared(ClearingFailure(error))
                throw error
            }
        }
        clearing = task
        defer { finishClearing() }
        try await task.value
    }

    private func sayNotCleared(_ failure: ClearingFailure) {
        failedClearing = failure
        onFailedClearing?(failure)
    }

    /// The panel says it no more until it fails again.
    func hideFailedClearing() { hidesFailedClearing = hasFailedToClear }

    /// Gets how a clearing from before the start went, when a change or the next try ended it.
    func lateClearingEnded(_ failure: ClearingFailure?) {
        if let failure { sayNotClearedLate(failure) } else { failedClearing = nil }
    }

    /// The user may have been told already, when it failed at the start.
    private func sayNotClearedLate(_ failure: ClearingFailure) { if !hasFailedToClear { sayNotCleared(failure) } }

    /// Finishes a clearing that gave way or that Gauge didn't live to finish, if there is one. While the panel is open
    /// that waits until it is closed.
    func finishClearing() {
        guard !holdsCleaning else { return }
        enqueue { [weak self] request in
            guard let self else { return }
            if store.mayOweClearing, await open(), !isEnding { try await store.finishClearing(since: request) }
            await endClearing()
        }
    }

    private func finishAfterQuiet() {
        finishLater(Self.quiet) { [store] in await store.isClearingOwed }
    }

    /// Finishes a clearing after `delay`, if `isNeeded` now, and not when this was asked for before.
    private func finishLater(_ delay: Duration, if isNeeded: @escaping @MainActor () async -> Bool) {
        finishing?.cancel()
        guard !isEnding else { return }
        finishing = Task {
            // Nothing waits when there is nothing to do, as after nearly every copy.
            guard await isNeeded(), !Task.isCancelled else { return }
            await mac.sleep(delay)
            if !Task.isCancelled { finishClearing() }
        }
    }

    /// While the tool is off: closes the store that was opened for a clearing, or sees to it that one that failed is
    /// tried again. While it is on, the hourly cleaning does that.
    private func endClearing() async {
        guard !isOn, !isEnding else { return }
        if await store.isClearingLeft {
            // Nothing is saved that would tell it.
            if let failure = await failureOfLateClearing() { sayNotClearedLate(failure) }
            // One that gave way has its next try already.
            if await !store.isClearingOwed { finishLater(.seconds(Self.hourly.interval)) { true } }
        } else if closesStore {
            closesStore = false
            await store.close()
        }
    }

    /// Why what the user had cleared before the start is still there; nil when it isn't, or that isn't known to have
    /// failed.
    private func failureOfLateClearing() async -> ClearingFailure? {
        if await store.isOpen { return await store.failureOfPending }
        guard store.files.clearing != nil, let openError, !openError.isBusy else { return nil }
        return ClearingFailure(openError)
    }

    /// Opens the store if it isn't open.
    func openStore() async throws {
        let wasOpen = await store.isOpen
        try await store.open()
        if !wasOpen { closesStore = !isOn }
    }

    // MARK: Looking

    /// How much is in the history, also while the tool is off: then it is open only for that. Nil when there is none,
    /// also none of a newer Gauge, and none is made.
    func contents() async throws -> HistoryContents? {
        guard !isEnding else { return nil }
        guard settings.isEnabled || store.files.hasDatabase else {
            return store.files.hasUnsupported ? HistoryContents(hasNewer: true) : nil
        }
        let (wasOpen, result) = await store.openAndCount()
        if !wasOpen { closesStore = !isOn }
        if !isOn { finishClearing() }
        return try result.get()
    }

    /// How many more items go with the next cleaning once `collection` is deleted. The user waits for it, so a rewrite
    /// gives way.
    func countLost(without collection: Int64) async throws -> Int {
        giveWay()
        return try await store.countLost(
            without: collection, keepsFor: settings.keepsFor.seconds, limit: settings.sizeLimit.bytes)
    }

    // MARK: Cleaning

    /// Deletes what is old or too much, once the cleanings before are done.
    func clean(mayRewrite: Bool) {
        guard !holdsCleaning else {
            heldCleaning = mayRewrite || heldCleaning == true
            return
        }
        enqueue { [weak self] request in
            guard let self, isOn, await open(), isOn, !isEnding else { return }
            try await store.clean(
                keepsFor: settings.keepsFor.seconds, limit: settings.sizeLimit.bytes, mayRewrite: mayRewrite,
                since: request)
        } whenPutOff: { [weak self] in
            self?.clean(mayRewrite: mayRewrite)
        }
    }

    /// Runs `work` once the cleanings before are done. `whenPutOff`: what is done when the panel opened before it began
    /// or stopped its rewrite.
    private func enqueue(
        _ work: @escaping @MainActor (SQLiteInterrupter.Request) async throws -> Void,
        whenPutOff: @escaping @MainActor () -> Void = {}
    ) {
        // From now on it gives way, also while it waits for its turn.
        let request = store.interrupter.request()
        cleaning = Task { [before = cleaning] in
            await withTaskCancellationHandler {
                await before?.value
            } onCancel: {
                before?.cancel()
            }
            guard !isEnding else { return }
            do {
                try await work(request)
            } catch is CancellationError {
                // It comes below.
            } catch {
                ClipFiles.logger.error("Couldn't clean the history: \(String(describing: error), privacy: .public)")
            }
            if Task.isCancelled { whenPutOff() }
        }
    }

    // MARK: Quitting

    /// Ends all it does, and waits for the copies that are being saved and for what the user cleared. For when Gauge
    /// quits. What is left of the clearing is done at the next start.
    func flush() async {
        isEnding = true
        // The store does one thing after the other, and writing its file anew can take seconds.
        store.interruptCleaning()
        finishing?.cancel()
        schedule()
        stopCleaning()
        // Without their sizes the pictures are saved at once.
        waiting.hurry()
        _ = await clearing?.result
        await saving?.value
        await taking.saving?.value
        await waiting.finish()
    }
}
