import Foundation
import Observation

/// What the Settings pages show of the history, and what they do with it.
@MainActor
@Observable
final class HistorySummary {
    /// What is in the history; nil before it was looked at, when there is none, and when it can't be read.
    private(set) var contents: HistoryContents?
    /// Whether it couldn't be read the last time.
    private(set) var isUnreadable = false
    /// Whether it is being cleared now.
    private(set) var isClearing = false
    /// Whether the last collection that was to be deleted is still there.
    private(set) var hasFailedToDelete = false
    @ObservationIgnored private let recorder: Recorder

    init(recorder: Recorder) { self.recorder = recorder }

    /// Why the history couldn't be cleared, as long as that is so.
    var failure: ClearingFailure? { recorder.failedClearing }
    /// Whether there is any, as far as is known.
    var hasHistory: Bool {
        contents.map { $0.loose.count + $0.kept.count > 0 || $0.hasNewer } ?? isUnreadable || failure != nil
    }
    /// Whether there is anything to clear, as far as is known.
    var canClear: Bool {
        contents.map { $0.loose.count > 0 || $0.hasNewer } ?? isUnreadable || failure != nil
    }

    /// Keeps ``contents`` up to date until the task is cancelled, as when the page goes.
    func follow() async {
        let changes = recorder.store.changes()
        await look()
        for await _ in changes { await look() }
    }

    private func look() async {
        do {
            let contents = try await recorder.contents()
            if contents != self.contents { self.contents = contents }
            if isUnreadable { isUnreadable = false }
        } catch {
            log(error)
            (contents, isUnreadable) = (nil, true)
        }
    }

    /// Clears the history. When that fails, ``failure`` says so.
    func clear() async {
        guard !isClearing else { return }
        isClearing = true
        defer { isClearing = false }
        try? await recorder.clearHistory()
    }

    /// Deletes what the settings no longer allow.
    func clean() { recorder.clean(mayRewrite: true) }

    // MARK: Collections

    /// Why a collection can't be called `name`; nil when it can. `id` is the one that is renamed, if any.
    func nameError(_ name: String, for id: Int64?) -> CollectionNameError? {
        ClipCollection.nameError(name, for: id, among: (contents?.collections ?? []).map(\.collection))
    }

    /// The color a new collection has at first: one that none has yet, or else each in turn.
    var nextColor: CollectionColor {
        let all = CollectionColor.allCases
        let used = (contents?.collections ?? []).map(\.collection.color)
        return all.first { !used.contains($0) } ?? all[used.count % all.count]
    }

    /// Names `id` and gives it a color, or makes a collection if it is nil. Throws a ``CollectionNameError`` when it
    /// can't have this name.
    func save(_ name: String, _ color: CollectionColor, as id: Int64?) async throws {
        if let error = nameError(name, for: id) { throw error }
        do {
            if let id {
                try await recorder.store.renameCollection(id, to: name, color)
            } else {
                _ = try await recorder.store.addCollection(name, color)
            }
        } catch {
            log(error)
            throw error
        }
    }

    /// Whether the collection `id` was deleted meanwhile. False as long as that isn't known.
    func isGone(_ id: Int64) -> Bool { contents.map { !$0.collections.contains { $0.id == id } } ?? false }

    /// Calls `tell` with ``countLost(without:)`` now and after each change, until the task is cancelled.
    func followLost(without id: Int64, _ tell: (Int?) -> Void) async {
        let changes = recorder.store.changes()
        tell(await countLost(without: id))
        for await _ in changes { tell(await countLost(without: id)) }
    }

    /// How many items are deleted soon if the collection `id` is, its own or older ones; nil when that can't be told.
    func countLost(without id: Int64) async -> Int? {
        do {
            return try await recorder.countLost(without: id)
        } catch {
            log(error)
            return nil
        }
    }

    /// Deletes the collection `id`. Its items stay, until they are too old or too much.
    func delete(_ id: Int64) async {
        do {
            try await recorder.store.deleteCollection(id)
            hasFailedToDelete = false
        } catch {
            log(error)
            hasFailedToDelete = true
        }
    }

    private func log(_ error: any Error) {
        // It has codes only.
        ClipFiles.logger.error("Settings couldn't use the history: \(String(describing: error), privacy: .public)")
    }
}
