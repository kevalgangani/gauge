import SwiftUI

/// Lies over the whole panel, so nothing behind it can be clicked, with `content` in its middle.
///
/// It comes as the system's alerts do, and goes at once: a dialog that fades away would still have the keyboard, and
/// show what was typed.
struct PanelCover<Content: View>: View {
    /// What a click beside the content does.
    var onClick: () -> Void = {}
    @ViewBuilder let content: Content

    @Environment(\.accessibilityReduceMotion) private var isStill
    /// Whether it has come. Nothing moves from then on.
    @State private var isThere = false

    var body: some View {
        let isShown = isThere || isStill
        ZStack {
            Color.black.opacity(isShown ? 0.25 : 0).contentShape(Rectangle()).onTapGesture(perform: onClick)
                .accessibilityHidden(true)
            content.padding(12).scaleEffect(isShown ? 1 : 0.96).opacity(isShown ? 1 : 0)
        }
        .onAppear { withAnimation(.easeOut(duration: 0.2)) { isThere = true } }
    }
}

/// The ground of a box on a ``PanelCover``. Nothing shows through it, whatever the panel's own ground is.
private struct CoverGround: ViewModifier {
    @Environment(\.colorSchemeContrast) private var contrast

    /// As those of an alert.
    private var radius: CGFloat { if #available(macOS 26, *) { 26 } else { 10 } }

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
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

    /// Sets a text in a dialog a little further in than the fields and buttons, as in an alert.
    func dialogText() -> some View { padding(.horizontal, 4) }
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

    /// Whether it only asks. Then it has the form of an alert: narrow, with its texts in the middle.
    private var isAlert: Bool { if case .delete = form.dialog { true } else { false } }

    var body: some View {
        VStack(alignment: isAlert ? .center : .leading, spacing: 10) {
            Text(verbatim: title).font(.headline).dialogText().accessibilityAddTraits(.isHeader)
            switch form.dialog {
            case .edit(let clip): EditDialog(form: form, kind: clip.kind)
            case .rename: NameDialog(form: form)
            case .newCollection(let ids): CollectionDialog(form: form, count: ids.count)
            case .delete:
                Text("You can't undo this.", bundle: .module).dialogText()
                if form.hint != nil { DialogHintLine(hint: form.hint, alignment: .top) }
            }
            buttons.padding(.top, 6)
        }
        .multilineTextAlignment(isAlert ? .center : .leading)
        .padding(EdgeInsets(top: 20, leading: 16, bottom: 16, trailing: 16))
        .frame(width: isAlert ? 260 : 390)
        .coverGround()
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: title))
        .accessibilityAddTraits(.isModal)
        .onAppear { if case .delete = form.dialog { announce(title) } }
        .onChange(of: form.hint) { _, hint in
            // VoiceOver stays in the field.
            if let hint, hint.isWarning || hint == .needsName { announce(String(localized: hint.text)) }
        }
    }

    private func announce(_ text: String) { AccessibilityNotification.Announcement(text).post() }

    private var title: String {
        switch form.dialog {
        case .edit(let clip):
            switch clip.kind {
            case .link: String(localized: "Edit Link", bundle: .module)
            case .color: String(localized: "Edit Color", bundle: .module)
            case .text, .image, .files: String(localized: "Edit Text", bundle: .module)
            }
        case .rename: String(localized: "Rename Item", bundle: .module)
        case .newCollection: String(localized: "New Collection", bundle: .module)
        case .delete(let ids): String(localized: "Delete \(ids.count) items?", bundle: .module)
        }
    }

    private var buttons: some View {
        // In an alert both are as wide.
        let width: CGFloat? = isAlert ? .infinity : nil
        return HStack(spacing: 8) {
            if !isAlert { Spacer() }
            Button(action: form.cancel) { Text("Cancel", bundle: .module).frame(maxWidth: width) }
                .disabled(form.isSaving)
            Button {
                form.confirm()
            } label: {
                Group {
                    switch form.dialog {
                    case .edit: Text("Save", bundle: .module)
                    case .rename: Text("Rename", bundle: .module)
                    case .newCollection: Text("Create", bundle: .module)
                    case .delete: Text("Delete", bundle: .module)
                    }
                }
                .frame(maxWidth: width)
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
    var alignment = Alignment.topLeading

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
        .dialogText()
        .frame(maxWidth: .infinity, minHeight: 16, alignment: alignment)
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
