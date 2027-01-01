import Foundation

/// Which files are gone.
extension PanelModel {
    /// Looks for the files of `clips`, once at each opening and after they were copied again. A disk that doesn't
    /// answer keeps only the rest of `clips` waiting, and a file that is still looked for isn't looked for twice.
    func lookForFiles(of clips: [Clip]) {
        let unknown = clips.filter { clip in
            guard clip.kind == .files, lookedFor[clip.id] != clip.date else { return false }
            lookedFor[clip.id] = clip.date
            return beingLookedFor[clip.id] != clip.date
        }
        guard !unknown.isEmpty else { return }
        Task { [weak self, store, find = files.find, opening] in
            for clip in unknown {
                guard self?.isOpen == true, self?.opening == opening else { return }
                self?.beingLookedFor[clip.id] = clip.date
                let content = try? await store.content(clip.id)
                let isGone =
                    if let content { await find(content, FileWatch()).allSatisfy { $0 == nil } } else { false }
                self?.found(clip, isGone: isGone)
            }
        }
    }

    /// What was found counts for a later opening too, unless the item was copied again since.
    private func found(_ clip: Clip, isGone: Bool) {
        if beingLookedFor[clip.id] == clip.date { beingLookedFor[clip.id] = nil }
        if isOpen, lookedFor[clip.id] == clip.date { setMissing(clip.id, isGone) }
    }
}

/// Reading what is pasted or copied, with its files.
extension PanelModel {
    /// What was asked for, while its files are being looked for.
    struct Searching {
        let action: PanelAction
        let ids: [Int64]
        let opening: Int
        /// ``PasteTurn/otherCopies`` of the first press.
        let otherCopies: Int
        /// The turns of the first and the last press that asked for it.
        var turns: ClosedRange<Int>
    }

    /// A dialog or Quick Look opens, or a card is dragged out. That ends the wait for files: the panel would close
    /// under it.
    func interrupt() {
        interruptions += 1
        files.wake()
    }

    /// The panel was closed. What is being looked for is of no use any more, but for a copy that is nearly done.
    func endWaits() {
        files.wake()
        files.keep(only: [])
    }

    /// Whether `action` on `clips` is what the last press asked for too, and their files are still being looked for.
    /// Then `turn` is one with that. Otherwise it is what is looked for from now on.
    func isRepeated(_ action: PanelAction, on clips: [Clip], _ turn: PasteTurn) -> Bool {
        guard clips.contains(where: { $0.kind == .files }) else { return false }
        let ids = clips.map(\.id)
        if let last = searching, last.turns.upperBound == turn.number - 1, last.otherCopies == turn.otherCopies,
            (last.action, last.ids, last.opening) == (action, ids, opening)
        {
            searching?.turns = last.turns.lowerBound...turn.number
            return true
        }
        searching = Searching(
            action: action, ids: ids, opening: opening, otherCopies: turn.otherCopies, turns: turn.number...turn.number)
        return false
    }

    /// All that was copied as `clips`, with their files. What is gone is left out, and when that is everything,
    /// ``problem`` says so. So are files whose disk doesn't answer in time: `leavesOut` tells of them, or a notice when
    /// nothing else is there.
    ///
    /// Nothing when the panel was closed meanwhile, or `wait` isn't wanted any more. With `evenIfClosed` the former is
    /// so only once it takes a while. A notice says so if the user was told to wait.
    func contents(
        of clips: [Clip], for wait: PanelWait, evenIfClosed: Bool = false
    ) async -> (items: [(id: Int64, content: Copied)], leavesOut: Bool) {
        let (opening, turn) = (opening, wait.turn)
        func isClosed() -> Bool { !isOpen || opening != self.opening }
        func isWanted(_ isLate: Bool) -> Bool {
            paster.isNewest(turn) && wait.isWanted && (!isClosed() || evenIfClosed && !isLate)
        }
        defer {
            files.forget()
            if searching?.turns.lowerBound == turn.number { searching = nil }
        }
        let read = await read(clips)
        if isClosed(), !evenIfClosed { return ([], false) }
        let found = await find(read, for: wait) { wait.left.contains($0) && isWanted($1) }
        guard isWanted(false), found.count == read.filter({ !wait.hasLooked || wait.left.contains($0.id) }).count else {
            explainEnd(of: wait, isClosed: isClosed(), isCopy: evenIfClosed)
            return ([], false)
        }
        for (id, content) in found where content.kind == .files && content.found.isGone { setMissing(id, true) }
        let contents = found.filter { _, content in
            content.kind != .files || !content.found.isOpen && !content.found.isGone
        }
        let leavesOut = found.contains { $0.content.found.isOpen }
        if contents.isEmpty {
            if leavesOut { paster.explain(.diskIsSilent) } else { fail(in: opening) }
        }
        return (contents, leavesOut)
    }

    /// Says what became of a `wait` that ended before the files were found, if the user was told of it. Who closes the
    /// panel knows that nothing is pasted, and who copies something else what is on the clipboard.
    func explainEnd(of wait: PanelWait, isClosed: Bool, isCopy: Bool) {
        if !isCopy {
            if !isClosed { wait.explainEnd() }
        } else if wait.isTold || isClosed && wait.isWanted, paster.isNewest(wait.turn) {
            paster.explain(.failed)
        }
    }

    /// Nothing when one of them couldn't be read. What was deleted is left out.
    private func read(_ clips: [Clip]) async -> [(id: Int64, content: Copied)] {
        // Writing the file anew can take seconds.
        recorder.giveWay()
        var read: [(id: Int64, content: Copied)] = []
        do {
            for clip in clips {
                if let content = try await store.content(clip.id) { read.append((clip.id, content)) }
            }
        } catch {
            log(error)
            return []
        }
        return read
    }

    /// `items` with what is known of their files. Those that aren't wanted any more are left out.
    private func find(
        _ items: [(id: Int64, content: Copied)], for wait: PanelWait, isWanted: (Int64, Bool) -> Bool
    ) async -> [(id: Int64, content: Copied)] {
        let lookedFor = items.filter { $0.content.kind == .files }
        guard !lookedFor.isEmpty else { return items }
        wait.begin(with: items.map(\.id))
        let found = await files.files(
            of: Dictionary(lookedFor.map { ($0.id, $0.content) }) { first, _ in first }, isWanted: isWanted,
            onSlow: { isSlow in
                if isSlow { wait.isTold = true }
                paster.noteSearch(isSlow)
            })
        await wait.lookForDeleted()
        return items.compactMap { item in
            guard wait.left.contains(item.id) else { return nil }
            guard item.content.kind == .files else { return item }
            guard let files = found[item.id] else { return nil }
            var item = item
            item.content.found = files
            return item
        }
    }
}
