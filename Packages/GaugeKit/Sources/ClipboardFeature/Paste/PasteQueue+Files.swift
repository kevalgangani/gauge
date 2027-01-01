import Foundation

/// Reading what is pasted, with its files.
extension PasteQueue {
    /// All that was copied as the items `press` is for, without those that are ``missing`` or ``silent``. Items that
    /// were deleted leave the queue. Nil when they couldn't be read, and a notice says so.
    func contents(for press: Press) async -> [Item]? {
        // Writing the file anew can take seconds.
        store.interruptCleaning()
        var read: [Item] = []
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
                let found = await find([item], isWanted: { !self.isOver(press) })
                if let first = found.first { return [first] }
                guard missing.contains(entry.id) else { return [] }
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
        !paster.isNewest(press.turn) || paster.yieldsToPanel(press.turn) || isOverruled(press)
    }

    /// What `items` are now, without those that were taken out or deleted, or whose files aren't there any more. What
    /// can't be read stays as it was.
    func latest(of items: [Item]) async -> [UUID: Copied] {
        store.interruptCleaning()
        var read: [Item] = []
        for item in items {
            do {
                guard let content = try await store.content(item.entry.clip.id) else { continue }
                read.append(Item(entry: item.entry, content: content))
            } catch {
                log(error)
                read.append(item)
            }
        }
        // With the panel open nothing can be pasted.
        let found = await find(read, isWanted: { self.panelOpening() == nil })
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
        let contents = Dictionary(lookedFor.map { ($0.entry.clip.id, $0.content) }) { first, _ in first }
        let found = await files.files(of: contents) { id, _ in
            isWanted() && entries.contains { $0.clip.id == id && ids.contains($0.id) }
        } onSlow: { isSlow in
            paster.noteSearch(isSlow)
            searched = isSlow ? ids : []
            // The keys count from now on.
            if !isSlow { pressedAt = max(pressedAt, mac.now()) }
        }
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
        if files.isGone { missing.formUnion(ids) } else { missing.subtract(ids) }
        if files.isOpen { silent.formUnion(ids) } else { silent.subtract(ids) }
    }
}
