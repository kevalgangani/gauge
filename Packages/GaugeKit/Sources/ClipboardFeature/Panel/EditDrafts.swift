import Foundation

/// What was typed in a dialog when the panel closed, until that dialog is opened again. It is only in memory, and is
/// never logged. What is for an item goes as soon as that is deleted, or has another text or name.
@MainActor
final class EditDrafts {
    /// What of which item was typed.
    enum Field: Hashable {
        case text(Int64)
        case name(Int64)
    }

    /// A collection that isn't made yet.
    struct Collection: Equatable {
        let name: String
        let color: CollectionColor
    }

    private struct Draft {
        /// What the item had when it was typed; nil when that was no name.
        let original: String?
        let typed: String
    }

    /// What an item has now.
    private enum Now {
        case unknown, deleted
        case there(String?)
    }

    private let store: ClipStore
    private var drafts: [Field: Draft] = [:] { didSet { if drafts.isEmpty { stopListening() } } }
    /// Whichever items it was for: the dialog is opened anew for others.
    var collection: Collection?
    /// Hears of changes in the history while there is something to keep for an item.
    private var listening: Task<Void, Never>?

    init(store: ClipStore) { self.store = store }

    deinit { listening?.cancel() }

    var count: Int { drafts.count + (collection == nil ? 0 : 1) }
    var isEmpty: Bool { count == 0 }

    /// What was typed for `field`, which has `original` now; nil when there is nothing.
    func typed(for field: Field, original: String?) -> String? {
        guard let draft = drafts[field] else { return nil }
        if draft.original != original { forget(field) }
        return drafts[field]?.typed
    }

    func keep(_ typed: String, for field: Field, original: String?) {
        drafts[field] = Draft(original: original, typed: typed)
        guard listening == nil else { return }
        listening = Task { [weak self, changes = store.changes()] in
            // It may have changed since it was read.
            await self?.check()
            for await _ in changes { await self?.check() }
        }
    }

    func forget(_ field: Field) { drafts[field] = nil }

    /// The same once something was saved after all, if what is kept is one of `texts`: what was saved, or the draft it
    /// was made of. What was typed since stays.
    func forget(_ field: Field, ifOneOf texts: [String?]) {
        if let typed = drafts[field]?.typed, texts.contains(typed) { forget(field) }
    }

    private func stopListening() {
        listening?.cancel()
        listening = nil
    }

    private func check() async {
        for field in drafts.keys {
            let now = await now(field)
            guard let draft = drafts[field] else { continue }
            switch now {
            // With the history closed or damaged.
            case .unknown: continue
            case .deleted: forget(field)
            case .there(let value): if value != draft.original { forget(field) }
            }
        }
    }

    private func now(_ field: Field) async -> Now {
        do {
            switch field {
            case .text(let id): return try await store.content(id).map { .there($0.text) } ?? .deleted
            case .name(let id): return try await store.clip(id).map { .there($0.name) } ?? .deleted
            }
        } catch {
            return .unknown
        }
    }
}
