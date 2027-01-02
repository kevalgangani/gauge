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
    @ObservationIgnored private weak var model: PanelModel?

    init(_ dialog: PanelDialog, of model: PanelModel) {
        self.dialog = dialog
        self.model = model
        switch dialog {
        case .edit(let clip): Task { await read(clip) }
        case .rename(let clip): name = clip.name ?? ""
        case .newCollection: color = Self.nextColor(after: model.collections)
        case .delete: break
        }
    }

    /// Views hear of a change once it is there, see `ObservationRegistrar.store`.
    nonisolated func withMutation<Member, Result>(
        keyPath: KeyPath<DialogForm, Member>, _ change: () throws -> Result
    ) rethrows -> Result { try _$observationRegistrar.store(change, thenTellOf: keyPath, in: self) }

    /// One that no collection has yet, or else each in turn.
    private static func nextColor(after collections: [ClipCollection]) -> CollectionColor {
        let all = CollectionColor.allCases
        let used = Set(collections.map(\.color))
        return all.first { !used.contains($0) } ?? all[collections.count % all.count]
    }

    private func read(_ clip: Clip) async {
        guard let model, !model.isHidden(clip), let text = await model.text(of: clip.id) else {
            // The line at the bottom of the panel says that it didn't work.
            if model?.form === self { model?.dialog = nil }
            return
        }
        original = text
        // What was typed when the panel closed.
        self.text = model.drafts.text(of: clip.id, original: text) ?? text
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

    /// Keeps the text that was typed for the next time its item is edited. To be called when the panel closes.
    func keepDraft() {
        guard case .edit(let clip) = dialog, let text, let original, let drafts = model?.drafts else { return }
        if hasChanges { drafts.keep(text, of: clip.id, original: original) } else { drafts.forget(clip.id) }
    }

    private func forgetDraft() { if case .edit(let clip) = dialog { model?.drafts.forget(clip.id) } }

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
