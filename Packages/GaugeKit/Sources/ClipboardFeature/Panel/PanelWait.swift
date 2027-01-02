import Foundation

/// A paste, copy or look from the panel that may have to wait for files, and what happens meanwhile. The user may have
/// gone on to something else by the time they are found.
@MainActor
final class PanelWait {
    let turn: PasteTurn
    /// Whether it ends with a write to the clipboard. What was copied since is kept then.
    let writes: Bool
    /// Whether files are looked for. Without that nothing was waited for.
    private(set) var hasLooked = false
    /// ``Paster/writes`` when the user was told to wait; nil before that.
    private var writesWhenTold: Int?
    /// ``Paster/writes`` when the pasting began.
    private var pastesSince: Int?
    /// What it is for, without what was deleted since.
    private(set) var left: Set<Int64> = []
    /// Whether the mouse button is still down, if it is for a drag.
    var isHeld: () -> Bool = { true }

    private weak var model: PanelModel?
    private let paster: Paster
    private let store: ClipStore
    private let interruptions: Int
    private var listening: Task<Void, Never>?

    init(_ turn: PasteTurn, writes: Bool = true, in model: PanelModel) {
        (self.turn, self.writes, self.model) = (turn, writes, model)
        (paster, store, interruptions) = (model.paster, model.store, model.interruptions)
    }

    /// Whether they were, or copies came for so long that the last one couldn't be saved. They learn of the end then.
    var isTold: Bool { writesWhenTold != nil || turn.clock.isGivenUp }

    /// Notes that the user is told to wait. What was copied since the press ends it then.
    func tell() { if writesWhenTold == nil { writesWhenTold = paster.writes } }

    /// Notes that it is pasted now.
    func beginPasting() { pastesSince = paster.writes }

    /// Whether the user still wants it: nothing was copied since the press, if they were told to wait, no dialog or
    /// Quick Look opened in the panel and no card was dragged, and not everything was deleted. Asked without waiting
    /// for anything, so it can be asked right before each write.
    var isWanted: Bool {
        guard isHeld() else { return false }
        guard hasLooked else { return true }
        if writes, isTold, paster.hasUserCopied(since: turn) { return false }
        return !isInterrupted && !left.isEmpty
    }

    /// Whether a dialog or Quick Look opened since, or a card was dragged.
    var isInterrupted: Bool { model.map { $0.dialog != nil || $0.interruptions != interruptions } ?? true }

    /// Notes that files are looked for, as part of the items `ids`, and follows which of those are deleted.
    func begin(with ids: [Int64]) {
        (hasLooked, left) = (true, Set(ids))
        listening = Task { [weak self, changes = store.changes()] in
            for await change in changes where change == .any { await self?.lookForDeleted() }
        }
    }

    /// Takes out what was deleted. One that can't be read stays.
    func lookForDeleted() async {
        guard hasLooked, let there = try? await store.clips(Array(left)) else { return }
        let gone = left.subtracting(there.map(\.id))
        guard !gone.isEmpty else { return }
        left.subtract(gone)
        model?.files.wake()
    }

    /// What is left of `items`.
    func latest(of items: [(id: Int64, content: Copied)]) async -> [Copied] {
        await lookForDeleted()
        return items.filter { !hasLooked || left.contains($0.id) }.map(\.content)
    }

    /// Says that nothing was pasted, if the user ``isTold``. Not when a paste of something else closed the panel.
    func explainEnd() {
        guard isTold, writes, let model else { return }
        let isItself = pastesSince != nil
        guard model.isOpen || isItself || !model.isPasting && paster.writes == writesWhenTold ?? paster.writes else {
            return
        }
        paster.explain(.notPasted)
    }

    func end() { listening?.cancel() }
}
