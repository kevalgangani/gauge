import SwiftUI

/// The three layouts as tiles with a sketch of each: click one to use it.
struct LayoutTiles: View {
    @Binding var selection: SwitcherLayout

    private static let tileHeight: CGFloat = 72
    private static let cornerRadius: CGFloat = 8

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(SwitcherLayout.allCases, id: \.self) { tile($0) }
        }
    }

    private func tile(_ layout: SwitcherLayout) -> some View {
        let isSelected = layout == selection
        let shape = RoundedRectangle(cornerRadius: Self.cornerRadius, style: .continuous)
        return Button {
            selection = layout
        } label: {
            VStack(spacing: 6) {
                sketch(of: layout)
                    .foregroundStyle(.tertiary)
                    .frame(maxWidth: .infinity)
                    .frame(height: Self.tileHeight)
                    .background(.fill.quinary, in: shape)
                    .overlay {
                        shape.strokeBorder(
                            isSelected ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(.separator),
                            lineWidth: isSelected ? 2.5 : 1)
                    }
                    .accessibilityHidden(true)
                Text(name(of: layout))
                    .font(.callout)
                    .fontWeight(isSelected ? .semibold : .regular)
                    .foregroundStyle(isSelected ? .primary : .secondary)
                    .multilineTextAlignment(.center)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(name(of: layout)))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    private func name(of layout: SwitcherLayout) -> LocalizedStringResource {
        switch layout {
        case .previews: LocalizedStringResource("Pictures of Windows", bundle: .switcherFeature)
        case .icons: LocalizedStringResource("App Icons and Pictures", bundle: .switcherFeature)
        case .simple: LocalizedStringResource("App Icons and Titles", bundle: .switcherFeature)
        }
    }

    @ViewBuilder private func sketch(of layout: SwitcherLayout) -> some View {
        switch layout {
        case .previews:
            HStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { _ in
                    VStack(alignment: .leading, spacing: 4) {
                        block(width: 28, height: 20)
                        block(width: 18, height: 3)
                    }
                }
            }
        case .icons:
            HStack(alignment: .top, spacing: 6) {
                ForEach(0..<4, id: \.self) { index in
                    VStack(spacing: 4) {
                        block(width: 18, height: 18)
                        // The mark under the chosen icon.
                        block(width: 18, height: 3).opacity(index == 1 ? 1 : 0)
                    }
                }
            }
        case .simple:
            VStack(spacing: 4) {
                ForEach(0..<3, id: \.self) { _ in
                    HStack(spacing: 5) {
                        block(width: 8, height: 8)
                        block(width: 58, height: 4)
                    }
                }
            }
        }
    }

    private func block(width: CGFloat, height: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: min(width, height) / 4, style: .continuous)
            .frame(width: width, height: height)
    }
}
