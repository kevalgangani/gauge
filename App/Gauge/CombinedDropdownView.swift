import GaugeCore
import GaugeUI
import SwiftUI

/// The Combined dropdown: a block for each chosen module, top to bottom (``CombinedBlock``).
struct CombinedDropdownView: View {
    let features: [any Feature]
    /// Shows a feature's own dropdown in place of this one.
    let showModule: @MainActor (any Feature) -> Void
    /// Told which feature's block is open, and nil once none is.
    let blockDidOpen: @MainActor ((any Feature)?) -> Void
    @Environment(\.disclosureSelection) private var openBlock

    var body: some View {
        DropdownContainer {
            DropdownHeader(title: "Combined", context: nil, value: nil, unit: nil)
        } content: {
            if features.isEmpty {
                Tile(title: nil) {
                    Text("Choose modules for this dropdown in Settings.")
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            ForEach(features, id: \.featureID) { feature in
                CombinedBlock(feature) { showModule(feature) }
            }
        }
        .onChange(of: openBlock?.openID) { _, id in
            blockDidOpen(features.first { CombinedBlock.id(of: $0.featureID) == id })
        }
    }
}
