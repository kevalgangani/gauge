import Foundation

/// What the panel asks before it does something.
enum PanelDialog: Equatable {
    /// Changing a text. ``PanelModel/text(of:)`` has all of it.
    case edit(Clip)
    case rename(Clip)
    /// Making a collection, and putting these items into it.
    case newCollection(for: [Int64])
    /// Whether these items are to be deleted.
    case delete([Int64])
}

/// What went wrong, for the panel to say. It has nothing of what was copied.
enum PanelProblem: Equatable {
    /// The list couldn't be read.
    case loading
    /// What the user wanted last wasn't done.
    case action
    /// The preview of a link that Gauge doesn't open was asked for.
    case skippedLink
    /// No new preview came.
    case noPreview

    /// What the panel's line says about a preview; nil for the others, which aren't about one.
    var previewText: LocalizedStringResource? {
        switch self {
        case .loading, .action: nil
        case .skippedLink:
            LocalizedStringResource("Gauge doesn't open links like this one", bundle: .clipboardFeature)
        case .noPreview: LocalizedStringResource("Gauge couldn't get a preview", bundle: .clipboardFeature)
        }
    }
}

/// What the panel's dialogs do once the user confirms them. Each closes its dialog when that worked.
extension PanelModel {
    /// The whole text of `id`, for editing; nil when it can't be read, and ``problem`` says so. Also nil when the panel
    /// was closed meanwhile.
    func text(of id: Int64) async -> String? {
        let opening = opening
        problem = nil
        var text: String?
        do { text = try await store.content(id)?.text } catch { log(error) }
        guard isOpen, opening == self.opening else { return nil }
        if text == nil { fail() }
        return text
    }

    /// Makes `text` the content of `id`. One with nothing but space in it isn't saved.
    func saveText(_ text: String, of id: Int64) async {
        guard !text.allSatisfy(\.isWhitespace) else { return }
        await closing { store in
            let old = try await store.content(id)?.digest
            let clip = try await store.replaceText(id, with: text)
            // A link that stays as it was may be from before the user agreed to previews.
            if let new = try? await store.content(id)?.digest, new != old { wasEdited(clip) }
        }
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
        let opening = opening
        var refused: CollectionNameError?
        await closing { store in
            do {
                _ = try await store.addCollection(name, color, with: ids)
            } catch let error as CollectionNameError {
                refused = error
                throw error
            }
        }
        if refused != nil, opening == self.opening { problem = nil }
        return refused
    }

    private func closing(_ body: (ClipStore) async throws -> Void) async {
        let (asked, opening) = (dialog, opening)
        if await change(body), dialog == asked, opening == self.opening { dialog = nil }
    }
}
