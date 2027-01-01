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
}

/// What is typed in the dialog that is open, and what confirming it does.
@MainActor
@Observable
final class DialogForm {
    let dialog: PanelDialog
    /// The name of the item or the collection.
    var name = "" { didSet { if name != oldValue { refused = nil } } }
    var color = CollectionColor.red
    /// The text that is edited; nil until it was read.
    var text: String?

    /// Whether it was confirmed and isn't done yet.
    private var isSaving = false
    private var hasFailed = false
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
        case _ where hasFailed: return .failed
        case .edit(let clip):
            guard let text else { return nil }
            return text.allSatisfy(\.isWhitespace) ? .needsText : clip.hasStyles ? .losesStyles : nil
        case .rename(let clip): return clip.name != nil && name.allSatisfy(\.isWhitespace) ? .losesName : nil
        case .newCollection: return nameError.map { $0 == .empty ? .needsName : .nameTaken }
        }
    }

    var canConfirm: Bool {
        guard !isSaving else { return false }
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
        guard canConfirm, let model else { return nil }
        (isSaving, hasFailed) = (true, false)
        return Task {
            await save(in: model)
            isSaving = false
            hasFailed = model.form === self && refused == nil
        }
    }

    private func save(in model: PanelModel) async {
        switch dialog {
        case .edit(let clip):
            guard let text else { return }
            // Nobody changed it, so its styles stay.
            if text == original { cancel() } else { await model.saveText(text, of: clip.id) }
        case .rename(let clip): await model.rename(clip.id, to: name)
        case .newCollection(let ids): refused = await model.addCollection(name, color, for: ids)
        case .delete(let ids): await model.delete(ids)
        }
    }

    /// Closes the dialog. What was typed is lost.
    func cancel() {
        guard let model, model.form === self else { return }
        forgetDraft()
        // The dialog has said so.
        if hasFailed { model.problem = nil }
        model.dialog = nil
    }
}
