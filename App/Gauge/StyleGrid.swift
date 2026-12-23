import GaugeUI
import SwiftUI

/// The styles a menu bar item can take, as tiles that show the item drawn in each: click one to
/// use it.
struct StyleGrid: View {
    let choices: [StyleChoice]
    let selected: StyleChoice?
    /// The ids of choices that can't be picked now.
    let unavailable: Set<String>
    let columns: Int
    let preview: (StyleChoice) -> AnyView
    let pick: (StyleChoice) -> Void

    init(
        choices: [StyleChoice], selected: StyleChoice?, unavailable: Set<String> = [], columns: Int = 6,
        preview: @escaping (StyleChoice) -> AnyView, pick: @escaping (StyleChoice) -> Void
    ) {
        self.choices = choices
        self.selected = selected
        self.unavailable = unavailable
        self.columns = columns
        self.preview = preview
        self.pick = pick
    }

    private static let spacing: CGFloat = 10
    private static let tileHeight: CGFloat = 44
    private static let cornerRadius: CGFloat = 8

    var body: some View {
        LazyVGrid(
            columns: Array(repeating: GridItem(.flexible(), spacing: Self.spacing, alignment: .top), count: columns),
            spacing: 12
        ) {
            ForEach(choices) { choice in
                tile(choice)
            }
        }
    }

    private func tile(_ choice: StyleChoice) -> some View {
        let isSelected = choice.id == selected?.id
        return Button {
            pick(choice)
        } label: {
            VStack(spacing: 5) {
                picture(choice, isSelected: isSelected)
                Text(choice.name)
                    .font(.callout)
                    .fontWeight(isSelected ? .semibold : .regular)
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(unavailable.contains(choice.id) && !isSelected)
        .accessibilityLabel(Text(choice.name))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func picture(_ choice: StyleChoice, isSelected: Bool) -> some View {
        let shape = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
        return preview(choice)
            .frame(maxWidth: .infinity)
            .frame(height: Self.tileHeight)
            .background(.fill.quinary, in: shape)
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(
                    isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.separator),
                    lineWidth: isSelected ? 2.5 : 1)
            }
            .accessibilityHidden(true)
    }
}
