import GaugeCore
import GaugeUI
import SwiftUI

/// The Combined dropdown: for each chosen module, top to bottom, its name and headline reading
/// (click it for the module's full dropdown) over its ``Feature/combinedSummary``.
///
/// The reading is the one the module's own dropdown header shows (``DropdownHeadline``), such as
/// memory used, so it matches the menu bar.
struct CombinedDropdownView: View {
    let features: [any Feature]
    /// Opens `feature`'s full dropdown in place of this one.
    let showModule: @MainActor (any Feature) -> Void

    var body: some View {
        DropdownContainer {
            Text("Combined")
                .font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
        } content: {
            if features.isEmpty {
                Text("Choose modules for this dropdown in Settings.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            ForEach(Array(features.enumerated()), id: \.offset) { _, feature in
                CombinedModuleBlock(feature: feature, showModule: showModule)
            }
        }
    }
}

/// One module of the Combined dropdown: its name and headline reading, then its summary.
private struct CombinedModuleBlock: View {
    let feature: any Feature
    let showModule: @MainActor (any Feature) -> Void
    @State private var headline: DropdownHeadline?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            titleRow
            feature.combinedSummary
                .onPreferenceChange(DropdownHeadlineKey.self) { headline = $0 }
        }
    }

    private var titleRow: some View {
        let name = type(of: feature).displayName
        return Button {
            showModule(feature)
        } label: {
            HStack(spacing: 6) {
                GaugeSymbol(type(of: feature).symbolName)
                    .frame(width: 14, height: 14)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                Text(name)
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 8)
                if let headline {
                    reading(headline)
                }
                Image(systemName: "chevron.right")
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 4)
        .accessibilityLabel(Text(name))
        .accessibilityValue(Text(verbatim: headline?.spokenText ?? ""))
        .accessibilityHint(Text("Opens the module's full dropdown."))
    }

    private func reading(_ headline: DropdownHeadline) -> some View {
        HStack(spacing: 8) {
            ForEach(Array(headline.parts.enumerated()), id: \.offset) { _, part in
                HStack(spacing: 2) {
                    if let symbol = part.symbol {
                        Image(systemName: symbol).font(.caption2).foregroundStyle(.secondary)
                    }
                    Text(verbatim: part.text)
                }
            }
        }
        .font(.subheadline)
        .monospacedDigit()
        .lineLimit(1)
        .accessibilityHidden(true)
    }
}
