import Foundation

/// Looking at the clipboard, and saving what was copied. Each copy is saved once, in order.
extension Recorder {
    var rules: IgnoreRules {
        IgnoreRules(
            skipsPrivate: settings.skipsPrivate, savesOtherDevices: settings.savesOtherDevices,
            apps: Set(settings.skippedApps), words: settings.skippedWords, secrets: settings.secrets)
    }

    /// What is on the clipboard with the change count `count`, noticed now.
    func notice(_ count: Int) -> Noted {
        Noted(count: count, front: mac.frontApp(), time: mac.now(), clearings: store.clearingCount)
    }

    /// Looks once, and saves what was copied since the last time. The timer calls it.
    func check() async {
        guard looksForAccess, !isEnding else { return }
        forgetOwnWrite()
        guard access == .allowed else {
            lookForAccess()
            if hasAsked, access == .notAsked, mac.changeCount() != askedCount { ask() }
            return
        }
        guard isWatching else { return }
        let count = mac.changeCount()
        guard saving == nil, taking.saving == nil else {
            // By the time it is read, another app may be in front.
            if count != lastCount, count != savingCopy?.count, count != noted?.count { noted = notice(count) }
            return
        }
        let known = noted.flatMap { $0.count == count ? $0 : nil }
        noted = nil
        guard known != nil || count != lastCount else { return }
        let copy = known ?? notice(count)
        savingCopy = copy
        let task = Task {
            await save(copy)
            saving = nil
            savingCopy = nil
        }
        saving = task
        await task.value
        await waiting.finish()
    }

    /// Reads `copy` and has it saved, unless another one takes its place before. That one is for the next look.
    private func save(_ copy: Noted) async {
        let session = session
        let front = copy.front
        func isCurrent() -> Bool { isWatching && self.session == session && mac.changeCount() == copy.count }
        // Gauge may be about to replace it, and have taken it.
        func isWanted() -> Bool { isCurrent() && !taking.isDone(copy.count) }
        await mac.sleep(Self.delay)
        guard isWanted() else { return }
        guard refreshAccess() else { return settle() }
        lastCount = copy.count
        let result = mac.read(front, rules)
        guard isWanted() else { return }
        noteRead(result, of: copy)
        if result == .nothing, copy.looks < Self.furtherLooks {
            noted = copy
            noted?.looks += 1
            return
        }
        guard case .copied(var copied) = result else { return taking.finish(copy.count) }
        // A rewrite takes seconds, in which the next copies would be missed.
        giveWayToCopy()
        let isOpen = await open()
        guard isWanted() else { return }
        taking.finish(copy.count)
        savingCopy = nil
        guard isOpen, let source = mac.source(front, rules) else { return }
        copied.source = source
        await keep(copied, copiedAs: copy, in: session)
    }

    /// Saves what was read in `session`, once what was copied before it is saved. Returns without waiting for the size
    /// of a picture. The store has to be open.
    func keep(_ copied: Copied, copiedAs copy: Noted, in session: Int) async {
        await waiting.add(copied) { size, hasWaited in
            // A rewrite may have begun meanwhile.
            if hasWaited { self.giveWayToCopy() }
            await self.store(copied, size: size, copiedAs: copy, in: session)
        }
    }

    /// Saves `copied` if it may be saved still: it may have waited for seconds. What was copied before the history was
    /// cleared or the recorder stopped isn't saved after that.
    private func store(_ copied: Copied, size: CGSize?, copiedAs copy: Noted, in session: Int) async {
        guard isWatching, self.session == session, mayStillSave(copied, copiedAs: copy) else { return }
        do {
            guard let clip = try await store.save(copied, size: size, ifClearedOnly: copy.clearings) else { return }
            hasFailed = false
            settle()
            if settings.playsSound { mac.playSound() }
            onSave?(clip)
            cleanAfterCopy()
        } catch {
            fail(error)
        }
    }

    /// Whether the rules, as they are now, still let `copied` be saved. Its app's marks are known only while it is on
    /// the clipboard.
    private func mayStillSave(_ copied: Copied, copiedAs copy: Noted) -> Bool {
        let (source, rules) = (copied.source, rules)
        guard !rules.skips(source), source.isOtherDevice ? rules.savesOtherDevices : !rules.skips(copy.front)
        else { return false }
        return mac.source(copy.front, rules) != nil || mac.changeCount() != copy.count
    }

    /// Opens the store if it isn't open. Whether it is now.
    func open() async -> Bool {
        do {
            try await openStore()
            openError = nil
            return true
        } catch {
            openError = error as? ClipStoreError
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
