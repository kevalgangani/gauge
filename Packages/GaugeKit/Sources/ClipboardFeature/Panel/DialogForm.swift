import Foundation
import Observation

/// What a dialog says under its field: why its button is off, or what the button takes away.
enum DialogHint: Equatable {
    /// Saving keeps the plain text only.
    case losesStyles
    /// There is no text to save.
    case needsText
    /// The name the item has goes.
    case losesName
    case needsName
    /// Another collection has the name, or a list that is always there.
    case nameTaken
    /// It was confirmed and couldn't be saved. What was typed is still there.
    case failed
    /// Nothing could be deleted.
    case notDeleted
    /// The item was deleted meanwhile. What was typed can still be copied.
    case deleted
    /// What was pasted would make the text too long to be edited.
    case tooLong
}

/// What is typed in the dialog that is open, and what confirming it does.
@MainActor
@Observable
final class DialogForm {
    let dialog: PanelDialog
    /// The name of the item or the collection.
    var name = "" { didSet { if name != oldValue { (refused, missesName) = (nil, true) } } }
    var color = CollectionColor.red
    /// The text that is edited; nil until it was read.
    var text: String? { didSet { refusedPaste = false } }

    /// Whether it was confirmed and isn't done yet.
    private(set) var isSaving = false
    private var hasFailed = false
    /// Whether the item was deleted meanwhile. There is nothing left to save then.
    private var isGone = false
    /// Whether something that would make the text too long was pasted last.
    private var refusedPaste = false
    /// Whether it says that a name is missing. Not before something was typed or tried: nobody did anything wrong yet.
    private var missesName = false
    /// Why the store didn't take the name, though nothing was wrong with it here.
    private var refused: CollectionNameError?
    /// The text as it was.
    @ObservationIgnored private var original: String?
    /// The draft it started with, if there was one: what was typed for the item, or the collection.
    @ObservationIgnored private var draft: String?
    @ObservationIgnored private var collectionDraft: EditDrafts.Collection?
    @ObservationIgnored private weak var model: PanelModel?

    init(_ dialog: PanelDialog, of model: PanelModel) {
        self.dialog = dialog
        self.model = model
        switch dialog {
        case .edit(let clip): Task { await read(clip) }
        // What was typed when the panel closed, if there is something.
        case .rename(let clip):
            draft = model.drafts.typed(for: .name(clip.id), original: clip.name)
            name = draft ?? clip.name ?? ""
        case .newCollection:
            let draft = model.drafts.collection
            collectionDraft = draft
            (name, color) = (draft?.name ?? "", draft?.color ?? .next(after: model.collections))
        case .delete: break
        }
    }

    /// Views hear of a change once it is there, see `ObservationRegistrar.store`.
    nonisolated func withMutation<Member, Result>(
        keyPath: KeyPath<DialogForm, Member>, _ change: () throws -> Result
    ) rethrows -> Result { try _$observationRegistrar.store(change, thenTellOf: keyPath, in: self) }

    private func read(_ clip: Clip) async {
        guard let model, !model.isHidden(clip), let text = await model.text(of: clip.id) else {
            // The line at the bottom of the panel says that it didn't work.
            if model?.form === self { model?.dialog = nil }
            return
        }
        original = text
        // What was typed when the panel closed.
        draft = model.drafts.typed(for: .text(clip.id), original: text)
        self.text = draft ?? text
    }

    /// Whether nothing can be typed now. What is there can still be selected and copied.
    var isLocked: Bool { isSaving || isGone }

    /// What was pasted isn't in the text, as that would be too long.
    func refusePaste() { refusedPaste = true }

    /// Whether something was typed that isn't saved. A color alone is chosen again in a moment.
    var hasChanges: Bool {
        switch dialog {
        case .edit: text != original
        case .rename(let clip): name != clip.name ?? ""
        case .newCollection: !name.isEmpty
        case .delete: false
        }
    }

    /// Keeps what was typed for the next time this is asked. To be called when the panel closes.
    func keepDraft() {
        guard let drafts = model?.drafts else { return }
        guard hasChanges else { return forgetDraft() }
        switch dialog {
        case .edit(let clip): if let text, let original { drafts.keep(text, for: .text(clip.id), original: original) }
        case .rename(let clip): drafts.keep(name, for: .name(clip.id), original: clip.name)
        case .newCollection: drafts.collection = .init(name: name, color: color)
        case .delete: break
        }
    }

    private func forgetDraft() {
        switch dialog {
        case .edit(let clip): if text != nil { model?.drafts.forget(.text(clip.id)) }
        case .rename(let clip): model?.drafts.forget(.name(clip.id))
        case .newCollection: model?.drafts.collection = nil
        case .delete: break
        }
    }

    /// Forgets the draft it started with, and what was kept when the panel closed while it was being saved.
    func wasSaved() {
        guard let drafts = model?.drafts else { return }
        switch dialog {
        case .edit(let clip): drafts.forget(.text(clip.id), ifOneOf: [text, draft])
        case .rename(let clip): drafts.forget(.name(clip.id), ifOneOf: [name, draft])
        case .newCollection:
            if drafts.collection?.name == name || drafts.collection == collectionDraft { drafts.collection = nil }
        case .delete: break
        }
    }

    // MARK: Confirming

    /// Why a collection can't have the name.
    private var nameError: CollectionNameError? {
        guard case .newCollection = dialog else { return nil }
        return refused ?? model?.nameError(name)
    }

    var hint: DialogHint? {
        switch dialog {
        case .delete: return hasFailed ? .notDeleted : nil
        case _ where isGone: return .deleted
        case _ where refusedPaste: return .tooLong
        case _ where hasFailed: return .failed
        case .edit(let clip):
            guard let text else { return nil }
            return text.allSatisfy(\.isWhitespace) ? .needsText : clip.hasStyles ? .losesStyles : nil
        case .rename(let clip): return clip.name != nil && name.allSatisfy(\.isWhitespace) ? .losesName : nil
        case .newCollection:
            guard let nameError else { return nil }
            return nameError != .empty ? .nameTaken : missesName ? .needsName : nil
        }
    }

    var canConfirm: Bool {
        guard !isLocked else { return false }
        return switch dialog {
        case .edit: text?.allSatisfy(\.isWhitespace) == false
        case .newCollection: nameError == nil
        case .rename, .delete: true
        }
    }

    /// Does what the dialog is for, and closes it when that worked. Nil when it can't be confirmed now, as while it is
    /// being saved.
    @discardableResult
    func confirm() -> Task<Void, Never>? {
        if !isLocked { missesName = true }
        guard canConfirm, let model else { return nil }
        (isSaving, hasFailed) = (true, false)
        return Task {
            await save(in: model)
            isSaving = false
            hasFailed = model.form === self && refused == nil && !isGone
        }
    }

    private func save(in model: PanelModel) async {
        switch dialog {
        case .edit(let clip):
            guard let text else { return }
            // Nobody changed it, so its styles stay.
            if text == original { close() } else { isGone = await !model.saveText(text, of: clip.id, from: self) }
        case .rename(let clip): isGone = await !model.rename(clip.id, to: name, from: self)
        case .newCollection(let ids): refused = await model.addCollection(name, color, for: ids, from: self)
        case .delete(let ids): await model.delete(ids, from: self)
        }
    }

    /// Closes the dialog, unless it is saving. What was typed is lost.
    func cancel() { if !isSaving { close() } }

    private func close() {
        guard let model, model.form === self else { return }
        forgetDraft()
        // The dialog has said so.
        if hasFailed { model.problem = nil }
        model.dialog = nil
    }
}
