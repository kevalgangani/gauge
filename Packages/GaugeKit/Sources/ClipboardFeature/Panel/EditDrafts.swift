import Foundation

/// What was typed in the edit dialog when the panel closed, until the item is edited again. It is only in memory, and
/// is never logged. It goes as soon as its item is deleted or has another text.
@MainActor
final class EditDrafts {
    private struct Draft {
        /// The item's text when it was edited.
        let original: String
        let text: String
    }

    private let store: ClipStore
    private var drafts: [Int64: Draft] = [:] { didSet { if drafts.isEmpty { stopListening() } } }
    /// Hears of changes in the history while there is something to keep.
    private var listening: Task<Void, Never>?

    init(store: ClipStore) { self.store = store }

    deinit { listening?.cancel() }

    var count: Int { drafts.count }
    var isEmpty: Bool { drafts.isEmpty }

    /// What was typed for the item `id`, whose text is `original` now; nil when there is nothing.
    func text(of id: Int64, original: String) -> String? {
        guard let draft = drafts[id] else { return nil }
        if draft.original != original { forget(id) }
        return drafts[id]?.text
    }

    func keep(_ text: String, of id: Int64, original: String) {
        drafts[id] = Draft(original: original, text: text)
        guard listening == nil else { return }
        listening = Task { [weak self, changes = store.changes()] in
            // It may have changed since it was read.
            await self?.check()
            for await _ in changes { await self?.check() }
        }
    }

    func forget(_ id: Int64) { drafts[id] = nil }

    private func stopListening() {
        listening?.cancel()
        listening = nil
    }

    private func check() async {
        for id in drafts.keys {
            // With the history closed or damaged, nobody knows.
            guard let content = try? await Optional(store.content(id)) else { continue }
            if let draft = drafts[id], draft.original != content?.text { forget(id) }
        }
    }
}
