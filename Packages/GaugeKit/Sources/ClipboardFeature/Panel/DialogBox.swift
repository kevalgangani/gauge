import SwiftUI

/// Lies over the whole panel, so nothing behind it can be clicked, with `content` in its middle.
struct PanelCover<Content: View>: View {
    /// What a click beside the content does.
    var onClick: () -> Void = {}
    @ViewBuilder let content: Content

    var body: some View {
        ZStack {
            Color.black.opacity(0.25).contentShape(Rectangle()).onTapGesture(perform: onClick)
                .accessibilityHidden(true)
            content.padding(12)
        }
    }
}

/// The ground of a box on a ``PanelCover``. Nothing shows through it, whatever the panel's own ground is.
private struct CoverGround: ViewModifier {
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        content.clipShape(shape)
            .background {
                shape.fill(Color(nsColor: .windowBackgroundColor)).shadow(color: .black.opacity(0.35), radius: 20, y: 8)
            }
            .overlay {
                shape.strokeBorder(contrast == .increased ? Color.primary : Color(nsColor: .separatorColor))
                    .allowsHitTesting(false)
            }
    }
}

extension View {
    /// Makes it a box on a ``PanelCover``.
    func coverGround() -> some View { modifier(CoverGround()) }
}

/// The field of a dialog in which the user types.
@MainActor
protocol DialogField: NSView {
    /// Whether it is for typing, and not only for reading.
    var takesKeyboard: Bool { get }
}

extension NSView {
    /// Gives the keyboard to the dialog's field in this view. The insertion point comes after what a name has, and
    /// stays where it was in a text.
    func focusDialogField() {
        guard let field = dialogField, window?.makeFirstResponder(field) == true else { return }
        guard let editor = (field as? NSTextField)?.currentEditor() else { return }
        editor.selectedRange = NSRange(location: editor.string.utf16.count, length: 0)
    }

    private var dialogField: (any DialogField)? {
        if let field = self as? any DialogField, field.takesKeyboard { return field }
        return subviews.lazy.compactMap(\.dialogField).first
    }
}

/// The dialog that is open in the panel. The panel's window gives Return and Escape to its ``DialogForm``.
struct DialogBox: View {
    @Bindable var form: DialogForm

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(verbatim: title).font(.system(size: 15, weight: .semibold)).accessibilityAddTraits(.isHeader)
            switch form.dialog {
            case .edit(let clip): EditDialog(form: form, kind: clip.kind)
            case .rename: NameDialog(form: form)
            case .newCollection(let ids): CollectionDialog(form: form, count: ids.count)
            case .delete:
                Text("You can't undo this.", bundle: .module).foregroundStyle(.quiet)
                if form.hint != nil { DialogHintLine(hint: form.hint) }
            }
            buttons.padding(.top, 4)
        }
        .padding(20)
        .frame(width: 390, alignment: .leading)
        .coverGround()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityAddTraits(.isModal)
        .onAppear { if case .delete = form.dialog { announce(title) } }
        .onChange(of: form.hint) { _, hint in
            // VoiceOver stays in the field.
            if let hint, hint.isWarning { announce(String(localized: hint.text)) }
        }
    }

    private func announce(_ text: String) { AccessibilityNotification.Announcement(text).post() }

    private var title: String {
        switch form.dialog {
        case .edit(let clip):
            switch clip.kind {
            case .link: String(localized: "Edit link", bundle: .module)
            case .color: String(localized: "Edit color", bundle: .module)
            case .text, .image, .files: String(localized: "Edit text", bundle: .module)
            }
        case .rename: String(localized: "Rename item", bundle: .module)
        case .newCollection: String(localized: "New collection", bundle: .module)
        case .delete(let ids): String(localized: "Delete \(ids.count) items?", bundle: .module)
        }
    }

    private var buttons: some View {
        HStack(spacing: 8) {
            Spacer()
            Button(action: form.cancel) { Text("Cancel", bundle: .module) }.disabled(form.isSaving)
            Button {
                form.confirm()
            } label: {
                switch form.dialog {
                case .edit: Text("Save", bundle: .module)
                case .rename: Text("Rename", bundle: .module)
                case .newCollection: Text("Create", bundle: .module)
                case .delete: Text("Delete", bundle: .module)
                }
            }
            .buttonStyle(.borderedProminent)
            .disabled(!form.canConfirm)
        }
        .controlSize(.large)
    }
}

/// The line under a field. It has its room also while it says nothing, so the dialog doesn't jump.
struct DialogHintLine: View {
    let hint: DialogHint?

    private var isWarning: Bool { hint?.isWarning == true }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            if isWarning {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).accessibilityHidden(true)
            }
            if let hint {
                Text(hint.text).foregroundStyle(isWarning ? Color.primary : .quiet)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .font(.callout)
        .frame(maxWidth: .infinity, minHeight: 16, alignment: .topLeading)
    }
}

extension DialogHint {
    /// Whether something is wrong, and not just missing yet.
    var isWarning: Bool { [.nameTaken, .failed, .notDeleted, .deleted, .tooLong].contains(self) }

    var text: LocalizedStringResource {
        switch self {
        case .losesStyles:
            LocalizedStringResource(
                "Only the plain text is saved. Its fonts and colors are removed.", bundle: .clipboardFeature)
        case .needsText: LocalizedStringResource("An empty text can't be saved.", bundle: .clipboardFeature)
        case .losesName: LocalizedStringResource("Its name will be removed.", bundle: .clipboardFeature)
        case .needsName: LocalizedStringResource("A collection needs a name.", bundle: .clipboardFeature)
        case .nameTaken: LocalizedStringResource("That name is already used.", bundle: .clipboardFeature)
        case .failed: LocalizedStringResource("That couldn't be saved. Try again.", bundle: .clipboardFeature)
        case .notDeleted:
            LocalizedStringResource("These items couldn't be deleted. Try again.", bundle: .clipboardFeature)
        case .deleted: LocalizedStringResource("This item was deleted.", bundle: .clipboardFeature)
        case .tooLong: LocalizedStringResource("This text is too long to edit here.", bundle: .clipboardFeature)
        }
    }
}
