import SwiftUI

/// Making a collection: its name and its color.
struct CollectionDialog: View {
    @Bindable var form: DialogForm
    /// How many items go into it.
    let count: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if count > 0 {
                Text("The \(count) items go into it.", bundle: .module).foregroundStyle(.quiet).dialogText()
                    .padding(.bottom, 4)
            }
            NameField(name: $form.name, isLocked: form.isLocked)
            DialogHintLine(hint: form.hint)
            HStack(spacing: 8) {
                Text("Color", bundle: .module).dialogText().accessibilityHidden(true)
                // As in Settings.
                Picker(selection: $form.color) {
                    CollectionColorChoices()
                } label: {
                    Text("Color", bundle: .module)
                }
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()
                .controlSize(.large)
                .disabled(form.isLocked)
            }
        }
    }
}
