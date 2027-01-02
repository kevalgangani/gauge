import Foundation

/// Which items are selected, by the user or by itself.
extension PanelModel {
    /// Selects `id` alone. `extending`, as with Command, adds it or takes it away; the last one stays. `range`, as
    /// with Shift, takes all from the one clicked before.
    func select(_ id: Int64, extending: Bool, range: Bool) {
        guard let place = clips.firstIndex(where: { $0.id == id }) else { return }
        choose()
        if range, let start = clips.firstIndex(where: { $0.id == anchor }) {
            let ids = clips[min(start, place)...max(start, place)].map(\.id)
            let chosen = start <= place ? ids : ids.reversed()
            selection = extending ? selection.filter { !chosen.contains($0) } + chosen : chosen
            return
        }
        anchor = id
        if extending, let index = selection.firstIndex(of: id) {
            if selection.count > 1 { selection.remove(at: index) }
        } else {
            selection = extending ? selection + [id] : [id]
        }
    }

    /// Selects every item that is loaded, or that is about to be.
    func selectAll() {
        if awaitsSelection {
            hasChosen = true
            steps.append { [weak self] in self?.selectAll() }
            return
        }
        choose()
        selection = clips.map(\.id)
    }

    /// Whether a list is on its way that decides what is selected. What is selected until then is of another one.
    var awaitsSelection: Bool { startsSelection && (typing != nil || loading != nil) }

    /// Selects the item `step` places after the one in focus, or the one at the end. Right after typing, that is one of
    /// the results.
    func move(_ step: Int) {
        if awaitsSelection {
            hasChosen = true
            steps.append { [weak self] in self?.move(step) }
            return
        }
        guard !clips.isEmpty else { return }
        let place = clips.firstIndex { $0.id == selection.last }.map { $0 + step } ?? 0
        select(clips[min(max(place, 0), clips.count - 1)].id, extending: false, range: false)
    }

    private func choose() { (startsSelection, hasChosen, left, steps) = (false, true, [], []) }

    /// The user is about to do something with what is selected, so nothing else is selected by itself.
    func noteChoice() { hasChosen = true }

    /// What a menu with all actions is for, to be asked when it opens and given to ``perform(_:on:)`` with the action.
    /// Right after typing, it waits for the results. Empty when there is nothing, or the panel was closed.
    func idsForMenu() async -> [Int64] {
        guard await isReady() else { return [] }
        choose()
        return selection
    }

    /// Selects what a stopped paste left: the next time the panel opens, or now if the user opened it meanwhile and
    /// chose nothing.
    func keepSelected(_ ids: [Int64]) async {
        guard !ids.isEmpty, !isOpen || !hasChosen else { return }
        (left, selection, startsSelection) = (ids, ids, true)
        await load()
    }

    /// Takes what isn't in the list any more out of the selection. When that was all, the next one that was in `old`
    /// is selected, or else the one before.
    func repairSelection(from old: [Clip]) {
        let listed = Set(clips.map(\.id))
        let kept = selection.filter(listed.contains)
        if !kept.isEmpty {
            if kept != selection { selection = kept }
            return
        }
        let place = old.firstIndex { $0.id == selection.last } ?? old.startIndex
        let next = old[place...].first { listed.contains($0.id) } ?? old[..<place].last { listed.contains($0.id) }
        selection = (next ?? clips.first).map { [$0.id] } ?? []
        anchor = selection.last
    }
}
