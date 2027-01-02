import Foundation
import Observation
import SwiftUI

/// Items that are pasted one after another. They are in memory only.
///
/// It knows of each item what its row shows. What is pasted is read from the store at that moment.
@MainActor
@Observable
final class PasteQueue {
    /// One place in it. The same item can have several.
    struct Entry: Identifiable, Equatable {
        let id: UUID
        /// Without its content if it is hidden.
        let clip: Clip
    }

    /// A key or button that was pressed, with what was true then.
    struct Press {
        /// The entries there were. What is copied later isn't meant.
        let known: Set<UUID>
        /// Whether all of them are to be pasted, and not only the first.
        let isForAll: Bool
        /// The app in front.
        let app: pid_t?
        /// The opening of the panel that was open, see ``panelOpening``.
        let opening: Int?
        let turn: PasteTurn
    }

    /// The press that is being done.
    struct Current {
        let press: Press
        /// Whether it is for files that had to be looked for.
        var hasLooked = false
        /// Whether the user was told to wait for them.
        var isTold = false
        /// Whether the user is to learn when it ends without a paste: they wait for it, or other apps' copies ended it.
        @MainActor var isToldOfEnd: Bool { isTold || press.turn.clock.isGivenUp }
        /// ``Paster/writes`` when the pasting began.
        var writes: Int?
    }

    /// An entry with all that was copied as it, read to be pasted.
    struct Item {
        let entry: Entry
        /// With its files, if it has any.
        var content: Copied
    }

    /// How long after the last press the user can hold the keys of the shortcut.
    private static let keyTime: Duration = .seconds(10)
    /// How often it asks whether all can be pasted now while they can't, and how late that may be.
    private static let asking = (interval: 2.0, tolerance: 0.5)

    /// The items, the next one first.
    private(set) var entries: [Entry] = [] { didSet { if entries != oldValue { entriesChanged() } } }
    /// The entries whose files couldn't be found when they were to be pasted. They stay, as their disk may come back,
    /// and are looked for again at each press. Others are pasted meanwhile.
    var missing: Set<UUID> = [] { didSet { if missing != oldValue { lookForRefusal() } } }
    /// The entries whose disk didn't answer in time. Their files may be there, so nothing is pasted in place of them.
    var silent: Set<UUID> = [] { didSet { if silent != oldValue { lookForRefusal() } } }
    /// The entries whose files are being looked for, once that takes a while.
    var searched: Set<UUID> = []
    /// Whether its box is open. What is copied joins the queue only then.
    var isOpen = false { didSet { if isOpen != oldValue { lookForRefusal() } } }
    /// Why all of them can't be pasted now; nil when they can, or can at least be copied as one.
    private(set) var refusal: ClipboardNotice?

    /// Closes the panel. It has lost the keyboard when this returns: ⌘V would go there otherwise.
    @ObservationIgnored var closePanel: () -> Void = {}
    /// A number for each opening of the panel; nil while it is closed.
    @ObservationIgnored var panelOpening: () -> Int? = { nil }
    /// Finds the files of the items.
    @ObservationIgnored let files: FileLookup

    @ObservationIgnored let mac: Mac
    @ObservationIgnored let recorder: Recorder
    @ObservationIgnored let store: ClipStore
    @ObservationIgnored let paster: Paster

    /// What was pressed and has to wait for what was pressed before.
    @ObservationIgnored private var presses: [Press] = []
    @ObservationIgnored var current: Current?
    /// When that was last, or when files were found that the user had to wait for.
    @ObservationIgnored var pressedAt: ContinuousClock.Instant
    /// Does what was pressed; nil when that is done.
    @ObservationIgnored private var working: Task<Void, Never>?
    /// Looks for items that were deleted or changed, while there are any.
    @ObservationIgnored private var listening: Task<Void, Never>?
    @ObservationIgnored private var stopAsking: (() -> Void)?

    /// `paster` is the one the panel uses too, so that neither disturbs the other.
    init(recorder: Recorder, paster: Paster) {
        self.recorder = recorder
        (mac, store) = (recorder.mac, recorder.store)
        self.paster = paster
        files = FileLookup(mac: recorder.mac)
        pressedAt = recorder.mac.now()
        files.onFound = { [weak self] in self?.found($1, for: $0) }
    }

    /// Views hear of a change once it is there, see `ObservationRegistrar.store`. The panel's button is one of them.
    nonisolated func withMutation<Member, Result>(
        keyPath: KeyPath<PasteQueue, Member>, _ change: () throws -> Result
    ) rethrows -> Result { try _$observationRegistrar.store(change, thenTellOf: keyPath, in: self) }

    /// The one that is pasted next.
    var next: Entry? { entries.first { !missing.contains($0.id) } }

    // MARK: What is in it

    /// Puts `clips` at the end.
    func add(_ clips: [Clip]) {
        let before = entries
        entries = before + clips.map { Entry(id: UUID(), clip: Self.presentable($0)) }
    }

    /// The same for something that was copied, if the box is open.
    func collect(_ clips: [Clip]) { if isOpen { add(clips) } }

    /// Moves the entries at these places to before the one at `target`.
    func move(from places: IndexSet, to target: Int) {
        var moved = entries
        moved.move(fromOffsets: places, toOffset: target)
        entries = moved
    }

    func remove(_ id: UUID) { entries = entries.filter { $0.id != id } }

    /// Empties it, and stops what is being pasted.
    func clear() {
        explainEnd()
        empty()
    }

    private func empty() {
        working?.cancel()
        (working, current, presses, entries) = (nil, nil, [], [])
    }

    /// Takes out items that were deleted.
    func forget(_ clipIDs: [Int64]) {
        let gone = Set(clipIDs)
        entries = entries.filter { !gone.contains($0.clip.id) }
    }

    /// Empties and closes it. For when the tool is turned off, or Gauge quits.
    func turnOff() {
        isOpen = false
        empty()
    }

    private static func presentable(_ clip: Clip) -> Clip { clip.isSecret ? clip.withoutContent : clip }

    private func entriesChanged() {
        missing = missing.intersection(entries.map(\.id))
        silent = silent.intersection(entries.map(\.id))
        lookForRefusal()
        files.keep(only: Set(entries.map(\.clip.id)))
        if entries.isEmpty {
            listening?.cancel()
            listening = nil
        } else if listening == nil {
            listening = Task { [weak self, changes = store.changes()] in
                // Something may have been deleted just before.
                await self?.refresh()
                for await _ in changes { await self?.refresh() }
            }
        }
    }

    /// Takes out what was deleted, and shows the others as they are now.
    func refresh() async {
        let asked = Set(entries.map(\.clip.id))
        guard !asked.isEmpty else { return }
        do {
            let found = try await store.clips(Array(asked))
            let clips = Dictionary(uniqueKeysWithValues: found.map { ($0.id, Self.presentable($0)) })
            forget(asked.filter { clips[$0] == nil })
            entries = entries.map { entry in clips[entry.clip.id].map { Entry(id: entry.id, clip: $0) } ?? entry }
        } catch {
            log(error)
        }
    }

    /// Nobody tells when Accessibility is given or a password field has the keyboard, so it is asked now and then while
    /// the box shows the answer.
    private func lookForRefusal() {
        let kinds = entries.filter { !missing.contains($0.id) && !silent.contains($0.id) }.map(\.clip.kind)
        let found = paster.refusal(toPaste: kinds, plainText: false)
        if found != refusal { refusal = found }
        let asks = isOpen && !ClipJoiner.canJoin(kinds, plainText: false)
        guard asks != (stopAsking != nil) else { return }
        stopAsking?()
        stopAsking = nil
        guard asks else { return }
        stopAsking = mac.every(Self.asking.interval, Self.asking.tolerance) { [weak self] in
            self?.lookForRefusal()
        }
    }

}

/// Pasting.
extension PasteQueue {
    /// Pastes the first item into the app in front and removes it. Waits for the end of that.
    func pasteNext() async { await press().value }

    /// Pastes all there are, in order, and removes them. Waits for the end of that.
    func pasteAll() async { await press(all: true).value }

    /// The same for a key or button that is pressed now. What was pressed before is done first. When that was only
    /// copied, or went wrong, those in line do nothing: they would replace what the user has yet to paste or to see to.
    ///
    /// All wait while the user holds keys, as with one of them ⌘V does something else: the shortcut can be pressed
    /// again and again without letting go of ⌃⌥⌘.
    ///
    /// Once the user was told to wait for files, further presses begin nothing until that is done.
    @discardableResult
    func press(all: Bool = false) -> Task<Void, Never> {
        if let working, let current, current.isTold, !hasMovedOn(current.press) { return working }
        pressedAt = mac.now()
        presses.append(
            Press(
                known: Set(entries.map(\.id)), isForAll: all, app: mac.frontPID(), opening: panelOpening(),
                turn: paster.takeTurn()))
        if let working { return working }
        let task = Task {
            while !Task.isCancelled, !presses.isEmpty {
                let press = presses.removeFirst()
                current = Current(press: press)
                let outcome = await paste(press)
                if !Task.isCancelled { current = nil }
                files.forget()
                if let outcome, outcome != .pasted, !Task.isCancelled { presses = [] }
            }
            // Another one works once this was canceled.
            if !Task.isCancelled { working = nil }
        }
        working = task
        return task
    }

    /// What `press` is for, as the queue is now.
    private func chosen(by press: Press) -> [Entry] {
        let there = entries.filter { press.known.contains($0.id) && !missing.contains($0.id) }
        // What comes after one that may be there isn't the next.
        return (press.isForAll ? there : Array(there.prefix(1))).filter { !silent.contains($0.id) }
    }

    /// Whether the user has opened the panel since, and is to keep it.
    func isOverruled(_ press: Press) -> Bool { panelOpening().map { $0 != press.opening } ?? false }

    /// What became of it; nil when it came too late, or there was nothing to paste.
    private func paste(_ press: Press) async -> Paster.Outcome? {
        let known = missing
        while !Task.isCancelled, !entries.isEmpty, !hasMovedOn(press) {
            guard await paster.waitUntilReady(keyWait, press.turn.clock) else {
                explainEnd()
                return .stopped(done: 0)
            }
            guard paster.isNewest(press.turn) else {
                explainEnd()
                return nil
            }
            // Read only now, so that it is what the history has.
            guard let items = await contents(for: press) else { return .failed }
            guard paster.isNewest(press.turn), !paster.yieldsToPanel(press.turn), !isOverruled(press) else {
                explainEnd()
                return nil
            }
            // One was deleted, moved or edited meanwhile, or the user holds the keys again.
            guard !hasMovedOn(press), items.map(\.entry) == chosen(by: press), paster.isReady else { continue }
            let notice = notice(of: press, hasItems: !items.isEmpty, known: known)
            if items.isEmpty { return explainNothing(notice) }
            let outcome = await paste(items, press, without: notice)
            // The next look tells why.
            if outcome != .overtaken { return outcome }
        }
        guard !Task.isCancelled else { return nil }
        // Those in line that the user has moved on from too were meant for the same.
        presses.removeAll(where: isPast)
        explainEnd()
        return nil
    }

    /// Says why there was nothing to paste.
    private func explainNothing(_ notice: ClipboardNotice?) -> Paster.Outcome? {
        if let notice { paster.explain(notice) } else { explainEnd() }
        // The next press in line would paste what comes after those files.
        return notice == .diskIsSilent ? .refused : nil
    }

    /// Says that nothing was pasted, if the user was told to wait for it or copies kept coming.
    private func explainEnd() {
        guard let current, current.isToldOfEnd, current.writes ?? paster.writes == paster.writes else { return }
        paster.explain(.notPasted)
    }

    /// What is to be said about files that `press` is for and that can't be pasted. The rows say it of those that were
    /// marked as gone before, in `known`.
    private func notice(of press: Press, hasItems: Bool, known: Set<UUID>) -> ClipboardNotice? {
        let meant = entries.map(\.id).filter { press.known.contains($0) && !missing.contains($0) }
        if (press.isForAll ? meant : Array(meant.prefix(1))).contains(where: silent.contains) {
            return hasItems ? .filesLeftOut : .diskIsSilent
        }
        let gone = missing.intersection(press.known)
        return !gone.isSubset(of: known) || !hasItems && !gone.isEmpty ? .filesGone : nil
    }

    private var keyWait: Paster.KeyWait { .until { self.pressedAt + Self.keyTime } }

    /// Pastes `items`. `notice` is what is to be said of files that aren't among them, once the others are pasted.
    private func paste(
        _ items: [Item], _ press: Press, without notice: ClipboardNotice?
    ) async -> Paster.Outcome {
        let contents = items.map(\.content)
        if let refusal = paster.refusal(toPaste: contents.map(\.kind), plainText: false) {
            paster.explain(refusal)
            return .refused
        }
        closePanel()
        current?.writes = paster.writes
        var left: Set<UUID> = []
        // What was there at first, and not when it was looked for again.
        func lost(_ marked: Set<UUID>) -> Bool { !left.isDisjoint(with: marked) }
        let outcome = await paster.paste(
            contents, plainText: false, into: press.app, in: press.turn, waitingForKeys: keyWait,
            checks: Paster.Checks(
                leavesOut: { notice != nil || lost(self.silent) || lost(self.missing) },
                latest: { [self] places in
                    let chosen = places.map { items[$0] }
                    let latest = await latest(of: chosen)
                    left.formUnion(chosen.map(\.entry.id).filter { latest[$0] == nil })
                    return chosen.compactMap { latest[$0.entry.id] }
                }, isWanted: { self.isWanted(items, press) }))
        let done = outcome.done(of: items.count)
        let finished = items.prefix(done).map(\.entry).filter { !left.contains($0.id) }
        entries = entries.filter { entry in !finished.contains { $0.id == entry.id } }
        // They were used last. What was asked for is done, so nothing is said when only this fails.
        do { try await store.touch(finished.map(\.clip.id)) } catch { log(error) }
        if outcome != .pasted {
            if outcome == .stopped(done: 0) { explainEnd() }
            guard done > 0, outcome != .copied else { return outcome }
            // The rest stays in the queue, unless the user has taken it out.
            let isLeft = items.dropFirst(done).contains { item in entries.contains { $0.id == item.entry.id } }
            if current?.isToldOfEnd == true, isLeft {
                paster.explain(.restNotPasted)
            } else if let notice {
                paster.explain(notice)
            }
            return outcome
        }
        if lost(silent) {
            paster.explain(press.isForAll ? .filesLeftOut : .diskIsSilent)
            return .refused
        }
        if let notice = lost(missing) ? .filesGone : notice { paster.explain(notice) }
        return .pasted
    }

    /// The errors of the store have codes only.
    func log(_ error: any Error, in function: StaticString = #function) {
        ClipFiles.logger.error(
            "The queue's \(function, privacy: .public) failed: \(String(describing: error), privacy: .public)")
    }
}
