import GaugeCore
import SwiftUI

/// The section that leads to another module, such as "GPU 17%" in CPU's dropdown: one line that
/// opens the other module's dropdown in place of this one.
///
/// It is a whole section, hairline included, so give it no ``Tile``. It shows nothing when the
/// module is off or not on this Mac.
public struct RelatedModuleRow: View {
    private let featureID: FeatureID
    @Environment(\.relatedModules) private var modules

    /// Creates the line for the module `featureID`.
    public init(_ featureID: FeatureID) {
        self.featureID = featureID
    }

    /// The section, or nothing.
    public var body: some View {
        if let summary = modules.summary(featureID) {
            Tile(title: nil) {
                Button {
                    modules.open(featureID)
                } label: {
                    line(summary)
                }
                .buttonStyle(.plain)
                .highlightsOnHover()
                .padding(.horizontal, -RowOutset.horizontal)
                .padding(.vertical, -RowOutset.vertical)
                .accessibilityHint(Text("Opens its dropdown.", bundle: .module))
            }
        }
    }

    private func line(_ summary: RelatedSummary) -> some View {
        HStack(spacing: 7) {
            GaugeSymbol(summary.symbolName)
                .foregroundStyle(.secondary)
                .frame(width: 16, height: 16)
                .accessibilityHidden(true)
            Text(summary.title).lineLimit(1)
            Spacer(minLength: 1)
            Text(verbatim: ValueRow.displayText(summary.value))
                .accessibilityLabel(Text(verbatim: ValueRow.spokenText(summary.value)))
                .dropdownValue()
                .layoutPriority(1)
            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
        }
        .padding(.horizontal, RowOutset.horizontal)
        .padding(.vertical, RowOutset.vertical)
        .contentShape(.rect)
    }
}
