import GaugeCore
import GaugeUI
import SwiftUI
import SystemKit

/// The Cores section: a bar for each core, and how busy each kind of core is.
struct CPUCoresSection: View {
    let model: CPUModel
    let preferences: CPUPreferences

    var body: some View {
        Tile(title: CPUDropdown.cores.title) {
            // After a failed read the bars stay, dimmed, as a graph does.
            LoadStateView(model.loadState == .loading ? .loading : .ready, minHeight: CPUCoreBars.height) {
                let groups = CPUCoreGroup.groups(of: model)
                CPUCoreBars(groups: groups, isAvailable: model.displayedLoad != nil)
                // One kind needs no name: the ring says how busy it is.
                if preferences.groupsCoresByKind, groups.count > 1 {
                    ForEach(groups, id: \.kind) { group in
                        ValueRow(label: group.title, value: group.text(in: model), dot: group.color)
                    }
                } else {
                    LegendRow(items: CPUCoreGroup.legend(of: model))
                }
            }
        }
    }
}

/// A bar for each core, in a block for each kind.
///
/// Plain rounded rectangles, not Swift Charts: see `ChartGeometry` in GaugeUI.
struct CPUCoreBars: View {
    static let height: CGFloat = 38
    private static let spacing: CGFloat = 3
    /// What is added to the spacing between two blocks.
    private static let blockGap: CGFloat = 6
    private static let shape = RoundedRectangle(cornerRadius: 3, style: .continuous)
    /// The shortest bar drawn, so an idle core shows which kind it is.
    private static let shortest: CGFloat = 2

    let groups: [CPUCoreGroup]
    /// `false` dims the bars and reads "No data".
    var isAvailable = true

    var body: some View {
        HStack(spacing: Self.spacing) {
            ForEach(groups, id: \.kind) { group in
                if group.kind != groups.first?.kind {
                    Color.clear.frame(width: Self.blockGap - Self.spacing)
                }
                ForEach(group.cores, id: \.number) { core in
                    bar(core, color: group.color)
                        .accessibilityElement()
                        .accessibilityLabel(name(of: core, in: group))
                        .accessibilityValue(
                            isAvailable
                                ? Text(verbatim: Formatters.percent(core.load ?? 0)) : Text("No data", bundle: .module))
                }
            }
        }
        .frame(height: Self.height)
        .dimmedWhenUnavailable(!isAvailable)
    }

    private func bar(_ core: CPUCoreGroup.Core, color: Color) -> some View {
        Self.shape.fill(.quaternary)
            .overlay(alignment: .bottom) {
                Self.shape.fill(color).frame(height: max(Self.height * (core.load ?? 0), Self.shortest))
            }
    }

    /// "Efficiency core 1", or "Core 3" where all are of one kind.
    private func name(of core: CPUCoreGroup.Core, in group: CPUCoreGroup) -> Text {
        groups.count > 1 ? Text(group.name(of: core)) : Text("Core \(core.number)", bundle: .module)
    }
}
