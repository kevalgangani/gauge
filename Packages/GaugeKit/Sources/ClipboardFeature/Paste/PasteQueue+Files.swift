import Foundation

/// Reading what is pasted, with its files.
extension PasteQueue {
    /// All that was copied as the items `press` is for, without those that are ``missing`` or ``silent``. Items that
    /// were deleted leave the queue. Nil when they couldn't be read, and a notice says so.
    func contents(for press: Press) async -> [Item]? {
        // Writing the file anew can take seconds.
        recorder.giveWay()
        var read: [Item] = []
        var tried: Set<UUID> = []
        do {
            for entry in entries where press.known.contains(entry.id) {
                guard let content = try await store.content(entry.clip.id) else {
                    forget([entry.clip.id])
                    continue
                }
                let item = Item(entry: entry, content: content)
                guard !press.isForAll else {
                    read.append(item)
                    continue
                }
                // Only the first that isn't gone. One whose disk doesn't answer keeps its turn, and so does one that
                // isn't waited for any more.
                let found = await find([item]) {
                    !self.isOver(press) && self.isNext(entry.id, for: press, after: tried)
                }
                if let first = found.first { return [first] }
                guard missing.contains(entry.id) else { return [] }
                tried.insert(entry.id)
            }
        } catch {
            log(error)
            paster.explain(.failed)
            return nil
        }
        return press.isForAll ? await find(read, isWanted: { !self.isOver(press) }) : []
    }

    /// Whether `press` will do nothing any more, whatever is found.
    private func isOver(_ press: Press) -> Bool {
        !paster.isNewest(press.turn) || paster.yieldsToPanel(press.turn) || isOverruled(press) || hasMovedOn(press)
    }

    /// Whether the user was told to wait for `press`, and is in another app than at the press or has copied something
    /// since the press. Without the notice, files are pasted as a text is, whatever was copied. Nor may a copy be lost
    /// after the first of several is pasted: Gauge may not have saved it, as with a password.
    ///
    /// The same once copies came for so long that the last one couldn't be saved.
    func hasMovedOn(_ press: Press) -> Bool {
        if press.turn.clock.isGivenUp { return true }
        guard let current, current.isTold else { return false }
        return mac.frontPID() != press.app || paster.hasUserCopied(since: press.turn)
    }

    /// Whether `press`, which waits in line, was meant for another app or for what was on the clipboard before.
    func isPast(_ press: Press) -> Bool {
        mac.frontPID() != press.app || paster.otherCopies != press.turn.otherCopies
    }

    /// Whether `items` are still to be pasted for `press`. Asked right before the write.
    func isWanted(_ items: [Item], _ press: Press) -> Bool {
        if hasMovedOn(press) || current?.hasLooked == true && isOverruled(press) { return false }
        guard !press.isForAll, let id = items.first?.entry.id else { return true }
        return isNext(id, for: press, after: missing)
    }

    /// Whether the entry `id` is the first that `press` can be for, passing over `others`.
    private func isNext(_ id: UUID, for press: Press, after others: Set<UUID>) -> Bool {
        entries.first { press.known.contains($0.id) && ($0.id == id || !others.contains($0.id)) }?.id == id
    }

    /// What `items` are now, without those that were taken out or deleted, or whose files aren't there any more. What
    /// can't be read stays as it was.
    func latest(of items: [Item]) async -> [UUID: Copied] {
        recorder.giveWay()
        var read: [Item] = []
        for item in items {
            do {
                guard let content = try await store.content(item.entry.clip.id) else {
                    forget([item.entry.clip.id])
                    continue
                }
                read.append(Item(entry: item.entry, content: content))
            } catch {
                log(error)
                read.append(item)
            }
        }
        // With the panel open nothing can be pasted.
        let found = await find(read) {
            self.panelOpening() == nil && self.current.map { !self.hasMovedOn($0.press) } != false
        }
        let there = Set(entries.map(\.id))
        let latest = Dictionary(uniqueKeysWithValues: found.map { ($0.entry.id, $0.content) })
        return latest.filter { there.contains($0.key) }
    }

    /// Those of `items` whose files are there, with them. The others are marked as gone or silent, but for those that
    /// were taken out of the queue or aren't wanted any more.
    private func find(_ items: [Item], isWanted: () -> Bool) async -> [Item] {
        let lookedFor = items.filter { $0.content.kind == .files }
        guard !lookedFor.isEmpty else { return items }
        let ids = Set(lookedFor.map(\.entry.id))
        current?.hasLooked = true
        let contents = Dictionary(lookedFor.map { ($0.entry.clip.id, $0.content) }) { first, _ in first }
        let found = await files.files(of: contents, clock: current?.press.turn.clock ?? PressClock()) { id, _ in
            isWanted() && entries.contains { $0.clip.id == id && ids.contains($0.id) }
        } onSlow: { isSlow in
            paster.noteSearch(isSlow)
            if isSlow { current?.isTold = true }
            searched = isSlow ? ids : []
            // The keys count from now on.
            if !isSlow { pressedAt = max(pressedAt, mac.now()) }
        }
        // One may have been deleted just now.
        await refresh()
        return items.compactMap { item in
            guard item.content.kind == .files else { return item }
            guard let found = found[item.entry.clip.id] else { return nil }
            mark(item.entry.clip.id, found)
            guard !found.isOpen, !found.isGone else { return nil }
            var item = item
            item.content.found = found
            return item
        }
    }

    /// An answer that comes late changes the mark too.
    func found(_ files: FoundFiles, for clipID: Int64) { mark(clipID, files) }

    private func mark(_ clipID: Int64, _ files: FoundFiles) {
        let ids = entries.filter { $0.clip.id == clipID }.map(\.id)
        missing = files.isGone ? missing.union(ids) : missing.subtracting(ids)
        silent = files.isOpen ? silent.union(ids) : silent.subtracting(ids)
    }
}
