import GaugeUI
import SwiftUI

/// The three layouts, each as a sketch of it.
struct LayoutTiles: View {
    @Binding var selection: SwitcherLayout

    var body: some View {
        PicturePicker(
            Text("Layout", bundle: .module), choices: SwitcherLayout.allCases, selected: selection, columns: 3,
            tileHeight: 72, name: { Text(name(of: $0)) }, select: { selection = $0 },
            picture: { sketch(of: $0).foregroundStyle(.tertiary) })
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

extension SwitcherLayout: Identifiable {
    var id: Self { self }
}
