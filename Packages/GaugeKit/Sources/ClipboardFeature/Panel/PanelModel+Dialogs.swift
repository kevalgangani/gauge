import Foundation

/// What the panel's dialogs do once the user confirms them. Each closes its dialog when that worked.
extension PanelModel {
    /// The whole text of `id`, for editing; nil when it can't be read, and ``problem`` says so.
    func text(of id: Int64) async -> String? {
        problem = nil
        do {
            if let text = try await store.content(id)?.text { return text }
        } catch {
            log(error)
        }
        fail()
        return nil
    }

    /// Makes `text` the content of `id`. One with nothing but space in it isn't saved.
    func saveText(_ text: String, of id: Int64) async {
        guard !text.allSatisfy(\.isWhitespace) else { return }
        await closing { _ = try await $0.replaceText(id, with: text) }
    }

    /// Names `id`; an empty name takes away the one it has.
    func rename(_ id: Int64, to name: String) async { await closing { try await $0.rename(id, to: name) } }

    /// Deletes `ids` for good. The one after them is selected then.
    func delete(_ ids: [Int64]) async {
        await closing { [weak self] store in
            try await store.delete(ids)
            self?.remove(ids)
        }
    }

    /// Why a collection can't be called `name`; nil when it can. `id` is the one that is renamed, if any.
    func nameError(_ name: String, for id: Int64? = nil) -> CollectionNameError? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty { return .empty }
        let others = collections.filter { $0.id != id }
        let isTaken = others.contains { ClipStore.folded($0.name) == ClipStore.folded(name) }
        return isTaken || ClipCollection.isReserved(name) ? .taken : nil
    }

    /// Makes a collection and puts `ids` into it. Returns why it can't have this name. When something else fails,
    /// ``problem`` says so.
    func addCollection(_ name: String, _ color: CollectionColor, for ids: [Int64]) async -> CollectionNameError? {
        if let error = nameError(name) { return error }
        var refused: CollectionNameError?
        await closing { store in
            do {
                let collection = try await store.addCollection(name, color)
                try await store.move(ids, toCollection: collection.id)
            } catch let error as CollectionNameError {
                refused = error
                throw error
            }
        }
        if refused != nil { problem = nil }
        return refused
    }

    private func closing(_ body: (ClipStore) async throws -> Void) async {
        let asked = dialog
        if await change(body), dialog == asked { dialog = nil }
    }
}
