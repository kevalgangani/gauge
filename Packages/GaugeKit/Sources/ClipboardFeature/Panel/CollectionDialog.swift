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
                    ForEach(CollectionColor.allCases, id: \.self) { choice in
                        Label {
                            Text(choice.name)
                        } icon: {
                            if let dot = choice.dot { Image(nsImage: dot) }
                        }
                        .tag(choice)
                    }
                } label: {
                    Text("Color", bundle: .module)
                }
                // Said so, as macOS 27 leaves pictures out of menus otherwise.
                .labelStyle(.titleAndIcon)
                .pickerStyle(.menu)
                .labelsHidden()
                .fixedSize()
                .controlSize(.large)
                .disabled(form.isLocked)
            }
        }
    }
}
