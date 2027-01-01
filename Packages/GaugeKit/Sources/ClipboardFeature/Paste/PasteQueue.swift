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
        /// The entries there were, to paste all of them; nil to paste the first.
        let all: Set<UUID>?
        /// The app in front.
        let app: pid_t?
        let turn: PasteTurn
    }

    /// How often it asks whether all can be pasted now while they can't, and how late that may be.
    private static let asking = (interval: 2.0, tolerance: 0.5)

    /// The items, the next one first.
    private(set) var entries: [Entry] = [] { didSet { if entries != oldValue { entriesChanged() } } }
    /// Whether its box is open. What is copied joins the queue only then.
    var isOpen = false { didSet { if isOpen != oldValue { lookForRefusal() } } }
    /// Why all of them can't be pasted now; nil when they can, or can at least be copied as one.
    private(set) var refusal: ClipboardNotice?

    /// Closes the panel. It has lost the keyboard when this returns: ⌘V would go there otherwise.
    @ObservationIgnored var closePanel: () -> Void = {}
    /// Finds the files of an item that are still there.
    @ObservationIgnored var findFiles: @Sendable (Copied) async -> [URL] = { await $0.foundFiles() }

    @ObservationIgnored private let mac: Mac
    @ObservationIgnored let store: ClipStore
    @ObservationIgnored let paster: Paster

    /// What was pressed and has to wait for what was pressed before.
    @ObservationIgnored private var presses: [Press] = []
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
    }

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
        let kinds = entries.map(\.clip.kind)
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

    /// The same for a key or button that is pressed now. What was pressed before is done first, and when that couldn't
    /// be pasted, those in line do nothing: they would replace what the user has yet to paste or to see to.
    @discardableResult
    func press(all: Bool = false) -> Task<Void, Never> {
        presses.append(Press(all: all ? Set(entries.map(\.id)) : nil, app: mac.frontPID(), turn: paster.takeTurn()))
        if let working { return working }
        let task = Task {
            while !Task.isCancelled, !presses.isEmpty {
                if await !paste(presses.removeFirst()), !Task.isCancelled { presses = [] }
            }
            // Another one works once this was canceled.
            if !Task.isCancelled { working = nil }
        }
        working = task
        return task
    }

    /// What `press` is for, as the queue is now.
    private func chosen(by press: Press) -> [Entry] {
        press.all.map { all in entries.filter { all.contains($0.id) } } ?? Array(entries.prefix(1))
    }

    /// Whether all of it was pasted.
    private func paste(_ press: Press) async -> Bool {
        while !Task.isCancelled, paster.isNewest(press.turn) {
            let chosen = chosen(by: press)
            guard !chosen.isEmpty, let contents = await contents(of: chosen) else { return false }
            await paster.waitForLast()
            // One was deleted or moved meanwhile.
            guard self.chosen(by: press).map(\.id) == chosen.map(\.id) else { continue }
            guard !Task.isCancelled, paster.isNewest(press.turn) else { return false }
            return await paste(contents, press)
        }
        return false
    }

    private func paste(_ items: [(entry: Entry, content: Copied)], _ press: Press) async -> Bool {
        let contents = items.map(\.content)
        if let refusal = paster.refusal(toPaste: contents.map(\.kind), plainText: false) {
            paster.explain(refusal)
            return false
        }
        closePanel()
        let outcome = await paster.paste(contents, plainText: false, into: press.app, in: press.turn)
        let done =
            switch outcome {
            case .pasted, .copied: items.count
            case .stopped(let done): done
            case .refused, .failed: 0
            }
        let finished = items.prefix(done).map(\.entry)
        entries.removeAll { entry in finished.contains { $0.id == entry.id } }
        // They were used last. What was asked for is done, so nothing is said when only this fails.
        do { try await store.touch(finished.map(\.clip.id)) } catch { log(error) }
        return outcome == .pasted
    }

    /// All that was copied as `chosen`. Items that were deleted leave the queue. Files that can't be found stay in it,
    /// as their disk may come back, and a notice says so. Nil when nothing can be pasted.
    private func contents(of chosen: [Entry]) async -> [(entry: Entry, content: Copied)]? {
        // Writing the file anew can take seconds.
        store.interruptCleaning()
        var contents: [(entry: Entry, content: Copied)] = []
        var missesFiles = false
        do {
            for entry in chosen {
                guard let content = try await store.content(entry.clip.id) else {
                    forget([entry.clip.id])
                    continue
                }
                if content.kind == .files, await findFiles(content).isEmpty {
                    missesFiles = true
                } else {
                    contents.append((entry, content))
                }
            }
        } catch {
            log(error)
            paster.explain(.failed)
            return nil
        }
        if missesFiles { paster.explain(.filesGone) }
        return contents.isEmpty && missesFiles ? nil : contents
    }

    /// The errors of the store have codes only.
    private func log(_ error: any Error, in function: StaticString = #function) {
        ClipFiles.logger.error(
            "The queue's \(function, privacy: .public) failed: \(String(describing: error), privacy: .public)")
    }
}
