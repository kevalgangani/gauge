import GaugeCore
import GaugeUI
import SwiftUI
import SystemKit

/// The Cores section: a bar for each core, and how busy each kind of core is.
struct CPUCoresSection: View {
    let model: CPUModel
    let preferences: CPUPreferences

    var body: some View {
        let load = model.displayedLoad
        Tile(title: CPUDropdown.cores.title) {
            // After a failed read the bars stay, dimmed, as a graph does.
            LoadStateView(model.loadState == .loading ? .loading : .ready, minHeight: CPUCoreBars.height) {
                let groups = CPUCoreGroup.groups(perCore: load?.perCore, topology: model.topology)
                CPUCoreBars(groups: groups, isAvailable: load != nil)
                // One kind needs no name: the ring says how busy it is.
                if groups.count > 1 {
                    if preferences.groupsCoresByKind {
                        ForEach(groups, id: \.kind, content: row)
                    } else {
                        LegendRow(items: groups.map(legendItem))
                    }
                }
            }
        }
    }

    private func row(_ group: CPUCoreGroup) -> some View {
        let count = group.cores.count
        return ValueRow(
            label: group.kind == .efficiency
                ? LocalizedStringResource("Efficiency, \(count) cores", bundle: .cpuFeature)
                : LocalizedStringResource("Performance, \(count) cores", bundle: .cpuFeature),
            value: text(group), dot: group.color)
    }

    private func legendItem(_ group: CPUCoreGroup) -> LegendItem {
        let count = group.cores.count
        return LegendItem(
            color: group.color,
            label: group.kind == .efficiency
                ? LocalizedStringResource("\(count) Efficiency", bundle: .cpuFeature)
                : LocalizedStringResource("\(count) Performance", bundle: .cpuFeature),
            value: text(group))
    }

    private func text(_ group: CPUCoreGroup) -> String {
        model.loadState.text(model.displayedLoad == nil ? nil : Formatters.percent(group.load))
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
                                ? Text(verbatim: Formatters.percent(core.load)) : Text("No data", bundle: .module))
                }
            }
        }
        .frame(height: Self.height)
        .dimmedWhenUnavailable(!isAvailable)
    }

    private func bar(_ core: CPUCoreGroup.Core, color: Color) -> some View {
        Self.shape.fill(.quaternary)
            .overlay(alignment: .bottom) {
                Self.shape.fill(color).frame(height: max(Self.height * core.load, Self.shortest))
            }
    }

    /// "Efficiency core 1", or "Core 3" when the cores can't be told apart.
    private func name(of core: CPUCoreGroup.Core, in group: CPUCoreGroup) -> Text {
        guard groups.count > 1 else { return Text("Core \(core.number)", bundle: .module) }
        return group.kind == .efficiency
            ? Text("Efficiency core \(core.number)", bundle: .module)
            : Text("Performance core \(core.number)", bundle: .module)
    }
}
