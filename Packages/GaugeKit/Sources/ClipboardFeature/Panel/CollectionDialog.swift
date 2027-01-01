import SwiftUI

/// Making a collection: its name and its color.
struct CollectionDialog: View {
    @Bindable var form: DialogForm
    /// How many items go into it.
    let count: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if count > 0 {
                Text("The \(count) items go into it.", bundle: .module).foregroundStyle(.quiet).padding(.bottom, 4)
            }
            NameField(name: $form.name, isLocked: form.isLocked)
            DialogHintLine(hint: form.hint)
            HStack(spacing: 9) {
                ForEach(CollectionColor.allCases, id: \.self) { color in
                    ColorButton(color: color, isChosen: form.color == color) { form.color = color }
                }
            }
            .disabled(form.isLocked)
            .accessibilityElement(children: .contain)
            .accessibilityLabel(Text("Color", bundle: .module))
        }
    }
}

private struct ColorButton: View {
    let color: CollectionColor
    let isChosen: Bool
    let choose: () -> Void

    var body: some View {
        Button(action: choose) {
            Circle().fill(Color(nsColor: color.native))
                .overlay { Circle().strokeBorder(.primary.opacity(0.2)) }
                .frame(width: 20, height: 20)
                // Told apart without color: a ring and a tick.
                .overlay {
                    if isChosen {
                        Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                            .shadow(color: .black.opacity(0.6), radius: 1)
                    }
                }
                .padding(3)
                .overlay { if isChosen { Circle().strokeBorder(Color.primary, lineWidth: 1.5) } }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(Text(color.name))
        .accessibilityLabel(Text(color.name))
        .accessibilityAddTraits(isChosen ? .isSelected : [])
    }
}

extension CollectionColor {
    var name: LocalizedStringResource {
        switch self {
        case .red: LocalizedStringResource("Red", bundle: .clipboardFeature)
        case .orange: LocalizedStringResource("Orange", bundle: .clipboardFeature)
        case .yellow: LocalizedStringResource("Yellow", bundle: .clipboardFeature)
        case .green: LocalizedStringResource("Green", bundle: .clipboardFeature)
        case .mint: LocalizedStringResource("Mint", bundle: .clipboardFeature)
        case .blue: LocalizedStringResource("Blue", bundle: .clipboardFeature)
        case .purple: LocalizedStringResource("Purple", bundle: .clipboardFeature)
        case .pink: LocalizedStringResource("Pink", bundle: .clipboardFeature)
        }
    }
}
