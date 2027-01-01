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
    private struct Press {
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

    /// An entry with all that was copied as it, read to be pasted.
    private struct Item {
        let entry: Entry
        let content: Copied
        /// The answer about its files, if it has any.
        let search: AsyncStream<Bool>?
    }

    /// How long a disk has to answer. Its files count as gone after that.
    static let diskTime: Duration = .seconds(2)
    /// How long after the last press the user can hold the keys of the shortcut.
    private static let keyTime: Duration = .seconds(10)
    /// How often it asks whether all can be pasted now while they can't, and how late that may be.
    private static let asking = (interval: 2.0, tolerance: 0.5)

    /// The items, the next one first.
    private(set) var entries: [Entry] = [] { didSet { if entries != oldValue { entriesChanged() } } }
    /// The entries whose files couldn't be found when they were to be pasted. They stay, as their disk may come back,
    /// and are looked for again at each press. Others are pasted meanwhile.
    private(set) var missing: Set<UUID> = [] { didSet { if missing != oldValue { lookForRefusal() } } }
    /// Whether its box is open. What is copied joins the queue only then.
    var isOpen = false { didSet { if isOpen != oldValue { lookForRefusal() } } }
    /// Why all of them can't be pasted now; nil when they can, or can at least be copied as one.
    private(set) var refusal: ClipboardNotice?

    /// Closes the panel. It has lost the keyboard when this returns: ⌘V would go there otherwise.
    @ObservationIgnored var closePanel: () -> Void = {}
    /// A number for each opening of the panel; nil while it is closed.
    @ObservationIgnored var panelOpening: () -> Int? = { nil }
    /// Finds the files of an item that are still there.
    @ObservationIgnored var findFiles: @Sendable (Copied) async -> [URL] = { await $0.foundFiles() }

    @ObservationIgnored private let mac: Mac
    @ObservationIgnored let store: ClipStore
    @ObservationIgnored let paster: Paster

    /// What was pressed and has to wait for what was pressed before.
    @ObservationIgnored private var presses: [Press] = []
    /// When that was last.
    @ObservationIgnored private var pressedAt: ContinuousClock.Instant
    /// The answers about files that are being looked for, by entry. The first one counts.
    @ObservationIgnored private var searches: [UUID: AsyncStream<Bool>] = [:]
    /// Does what was pressed; nil when that is done.
    @ObservationIgnored private var working: Task<Void, Never>?
    /// Looks for items that were deleted or changed, while there are any.
    @ObservationIgnored private var listening: Task<Void, Never>?
    @ObservationIgnored private var stopAsking: (() -> Void)?

    /// `paster` is the one the panel uses too, so that neither disturbs the other.
    init(mac: Mac, store: ClipStore, paster: Paster) {
        self.mac = mac
        self.store = store
        self.paster = paster
        pressedAt = mac.now()
    }

    /// The one that is pasted next.
    var next: Entry? { entries.first { !missing.contains($0.id) } }

    // MARK: What is in it

    /// Puts `clips` at the end.
    func add(_ clips: [Clip]) {
        entries += clips.map { Entry(id: UUID(), clip: Self.presentable($0)) }
    }

    /// The same for something that was copied, if the box is open.
    func collect(_ clips: [Clip]) { if isOpen { add(clips) } }

    /// Moves the entries at these places to before the one at `target`.
    func move(from places: IndexSet, to target: Int) { entries.move(fromOffsets: places, toOffset: target) }

    func remove(_ id: UUID) { entries.removeAll { $0.id == id } }

    /// Empties it, and stops what is being pasted.
    func clear() {
        working?.cancel()
        (working, presses, entries) = (nil, [], [])
    }

    /// Takes out items that were deleted.
    func forget(_ clipIDs: [Int64]) {
        let gone = Set(clipIDs)
        entries.removeAll { gone.contains($0.clip.id) }
    }

    /// Empties and closes it. For when the tool is turned off, or Gauge quits.
    func turnOff() {
        isOpen = false
        clear()
    }

    private static func presentable(_ clip: Clip) -> Clip { clip.isSecret ? clip.withoutContent : clip }

    private func entriesChanged() {
        missing.formIntersection(entries.map(\.id))
        lookForRefusal()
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
    private func refresh() async {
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
        let kinds = entries.filter { !missing.contains($0.id) }.map(\.clip.kind)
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

    // MARK: Pasting

    /// Pastes the first item into the app in front and removes it. Waits for the end of that.
    func pasteNext() async { await press().value }

    /// Pastes all there are, in order, and removes them. Waits for the end of that.
    func pasteAll() async { await press(all: true).value }

    /// The same for a key or button that is pressed now. What was pressed before is done first. When that was only
    /// copied, or went wrong, those in line do nothing: they would replace what the user has yet to paste or to see to.
    ///
    /// All wait while the user holds keys, as with one of them ⌘V does something else: the shortcut can be pressed
    /// again and again without letting go of ⌃⌘.
    @discardableResult
    func press(all: Bool = false) -> Task<Void, Never> {
        pressedAt = mac.now()
        presses.append(
            Press(
                known: Set(entries.map(\.id)), isForAll: all, app: mac.frontPID(), opening: panelOpening(),
                turn: paster.takeTurn()))
        if let working { return working }
        let task = Task {
            while !Task.isCancelled, !presses.isEmpty {
                let outcome = await paste(presses.removeFirst())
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
        return press.isForAll ? there : Array(there.prefix(1))
    }

    /// Whether the user has opened the panel since, and is to keep it.
    private func isOverruled(_ press: Press) -> Bool { panelOpening().map { $0 != press.opening } ?? false }

    /// What became of it; nil when it came too late, or there was nothing to paste.
    private func paste(_ press: Press) async -> Paster.Outcome? {
        let known = missing
        while !Task.isCancelled, !entries.isEmpty {
            guard await paster.waitUntilReady(keyWait) else { return .stopped(done: 0) }
            guard paster.isNewest(press.turn) else { return nil }
            // Read only now, so that it is what the history has.
            guard let items = await contents(for: press) else { return .failed }
            guard paster.isNewest(press.turn), !paster.yieldsToPanel(press.turn), !isOverruled(press) else {
                return nil
            }
            // One was deleted, moved or edited meanwhile, or the user holds the keys again.
            guard items.map(\.entry) == chosen(by: press), paster.isReady else { continue }
            // The rows say it of those that were marked before.
            let gone = missing.intersection(press.known)
            if !gone.isSubset(of: known) || items.isEmpty && !gone.isEmpty { paster.explain(.filesGone) }
            return items.isEmpty ? nil : await paste(items, press)
        }
        return nil
    }

    private var keyWait: Paster.KeyWait { .until { self.pressedAt + Self.keyTime } }

    private func paste(_ items: [Item], _ press: Press) async -> Paster.Outcome {
        let contents = items.map(\.content)
        if let refusal = paster.refusal(toPaste: contents.map(\.kind), plainText: false) {
            paster.explain(refusal)
            return .refused
        }
        closePanel()
        var left: Set<UUID> = []
        let outcome = await paster.paste(
            contents, plainText: false, into: press.app, in: press.turn, waitingForKeys: keyWait
        ) { [self] places in
            let chosen = places.map { items[$0] }
            let latest = await latest(of: chosen)
            left.formUnion(chosen.map(\.entry.id).filter { latest[$0] == nil })
            return chosen.compactMap { latest[$0.entry.id] }
        }
        let done =
            switch outcome {
            case .pasted, .copied: items.count
            case .stopped(let done): done
            case .refused, .failed: 0
            }
        let finished = items.prefix(done).map(\.entry).filter { !left.contains($0.id) }
        entries.removeAll { entry in finished.contains { $0.id == entry.id } }
        // They were used last. What was asked for is done, so nothing is said when only this fails.
        do { try await store.touch(finished.map(\.clip.id)) } catch { log(error) }
        return outcome
    }

    /// What `items` are now, without those that were taken out or deleted. What can't be read stays as it was.
    private func latest(of items: [Item]) async -> [UUID: Copied] {
        store.interruptCleaning()
        var latest: [UUID: Copied] = [:]
        for item in items {
            do { latest[item.entry.id] = try await store.content(item.entry.clip.id) } catch {
                log(error)
                latest[item.entry.id] = item.content
            }
        }
        let there = Set(entries.map(\.id))
        return latest.filter { there.contains($0.key) }
    }

    /// All that was copied as the items `press` is for, without those that are ``missing``. Items that were deleted
    /// leave the queue. Nil when they couldn't be read, and a notice says so.
    private func contents(for press: Press) async -> [Item]? {
        // Writing the file anew can take seconds.
        store.interruptCleaning()
        var read: [Item] = []
        do {
            for entry in entries where press.known.contains(entry.id) {
                guard let content = try await store.content(entry.clip.id) else {
                    forget([entry.clip.id])
                    continue
                }
                let search = content.kind == .files ? look(for: entry, content) : nil
                let item = Item(entry: entry, content: content, search: search)
                // Only the first that is there.
                if !press.isForAll, await isThere(item) { return [item] }
                read.append(item)
            }
        } catch {
            log(error)
            paster.explain(.failed)
            return nil
        }
        guard press.isForAll else { return [] }
        var found: [Item] = []
        // They were all looked for at the same time.
        for item in read where await isThere(item) { found.append(item) }
        return found
    }

    // MARK: Files

    /// Looks for the files of `entry`, and marks it when they are gone or their disk doesn't answer in time. One that
    /// is still looked for isn't looked for twice. An answer that comes later changes the mark.
    private func look(for entry: Entry, _ content: Copied) -> AsyncStream<Bool> {
        if let search = searches[entry.id] { return search }
        let (answers, answer) = AsyncStream.makeStream(of: Bool.self)
        searches[entry.id] = answers
        let clock = Task { [weak self, mac] in
            await mac.sleep(Self.diskTime)
            guard !Task.isCancelled else { return }
            self?.mark(entry.id, isMissing: true)
            answer.yield(false)
            answer.finish()
        }
        Task { [weak self, findFiles] in
            let isGone = await findFiles(content).isEmpty
            clock.cancel()
            self?.searches[entry.id] = nil
            self?.mark(entry.id, isMissing: isGone)
            answer.yield(!isGone)
            answer.finish()
        }
        return answers
    }

    /// Whether `item` can be pasted. An answer that was given up before is over, and the files aren't there.
    private func isThere(_ item: Item) async -> Bool {
        guard let search = item.search else { return true }
        for await isThere in search { return isThere }
        return false
    }

    private func mark(_ id: UUID, isMissing: Bool) {
        guard entries.contains(where: { $0.id == id }) else { return }
        if isMissing { missing.insert(id) } else { missing.remove(id) }
    }

    /// The errors of the store have codes only.
    private func log(_ error: any Error, in function: StaticString = #function) {
        ClipFiles.logger.error(
            "The queue's \(function, privacy: .public) failed: \(String(describing: error), privacy: .public)")
    }
}
