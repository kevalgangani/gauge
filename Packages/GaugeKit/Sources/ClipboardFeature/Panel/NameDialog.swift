import AppKit
import SwiftUI

/// Naming an item.
struct NameDialog: View {
    @Bindable var form: DialogForm

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            NameField(name: $form.name, isLocked: form.isLocked)
            DialogHintLine(hint: form.hint)
        }
    }
}

/// A field for a name, with the word above it.
struct NameField: View {
    @Binding var name: String
    let isLocked: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Name", bundle: .module).foregroundStyle(.quiet).dialogText().accessibilityHidden(true)
            FocusedField(text: $name, label: String(localized: "Name", bundle: .module), isLocked: isLocked)
        }
    }
}

/// The system's text field. It has the keyboard as soon as it is there, which SwiftUI's has only later.
private struct FocusedField: NSViewRepresentable {
    @Binding var text: String
    let label: String
    let isLocked: Bool

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSTextField {
        let field = Field(string: text)
        field.controlSize = .large
        field.font = .systemFont(ofSize: NSFont.systemFontSize(for: .large))
        field.bezelStyle = .roundedBezel
        field.usesSingleLineMode = true
        field.cell?.isScrollable = true
        field.setAccessibilityLabel(label)
        field.cell?.setAccessibilityLabel(label)
        field.delegate = context.coordinator
        field.setContentHuggingPriority(.defaultLow, for: .horizontal)
        field.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        return field
    }

    func updateNSView(_ field: NSTextField, context: Context) {
        context.coordinator.onChange = { text = $0 }
        if field.stringValue != text { field.stringValue = text }
        guard field.isEditable == isLocked else { return }
        // Not turned off: it would lose the keyboard, and nothing of it could be copied.
        (field.isEditable, field.isSelectable) = (!isLocked, true)
        (field.currentEditor() as? NSTextView)?.isEditable = !isLocked
    }

    final class Coordinator: NSObject, NSTextFieldDelegate {
        var onChange: (String) -> Void = { _ in }

        func controlTextDidChange(_ notification: Notification) {
            if let field = notification.object as? NSTextField { onChange(field.stringValue) }
        }
    }

    private final class Field: NSTextField, DialogField {
        let takesKeyboard = true

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            // SwiftUI moves it, as when the dialog has faded in. Asked for again, the keyboard would go to the panel
            // while the name is saved, or else all that was typed would be selected, and the next key would replace it.
            if currentEditor() == nil { window?.makeFirstResponder(self) }
        }
    }
}
