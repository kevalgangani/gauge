import Foundation
import GaugeCore
import GaugeUI
import SwiftUI

/// The first section of the dropdown: the ring of the core groups, beside the load average, the
/// uptime and the chip.
struct CPUOverview: View {
    let model: CPUModel
    /// Whether the kinds of cores stand under the ring, as the key to its colours: for someone who hid
    /// the Cores section, where they are otherwise.
    var showsCoreKinds = false
    /// Whether the system's and the user's share stand under the ring, which doesn't tell them apart:
    /// for someone who hid the Usage history, where they are otherwise.
    var showsShares = false
    @Environment(\.dropdownPalette) private var palette
    @Environment(\.isDropdownSummary) private var isSummary

    var body: some View {
        // The uptime goes on while monitoring is paused.
        TimelineView(.periodic(from: .now, by: 60)) { context in
            VStack(spacing: 0) {
                OverviewSection(rows: rows(at: context.date)) { CPURing(model: model) }
                legends
            }
        }
    }

    /// The legends of the hidden sections, for which Combined has no room.
    @ViewBuilder private var legends: some View {
        let kinds = showsCoreKinds ? CPUCoreGroup.legend(of: model) : []
        // Without their dots, whose colours mean something else in the ring.
        let shares = showsShares ? CPUUsageSection.legend(of: model, palette: palette).map(\.withoutDot) : []
        if !isSummary, !kinds.isEmpty || !shares.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                LegendRow(items: kinds)
                LegendRow(items: shares)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 12)
        }
    }

    private func rows(at now: Date) -> [OverviewRow] {
        let load = model.displayedLoadAverage?.oneMinute
        let uptime = model.bootTime.map { Self.uptimeText(now.timeIntervalSince($0)) }
        return [
            OverviewRow(
                id: "load", symbolName: "gauge.load",
                value: model.loadAverageState.text(load.map(CPUMonitor.formatLoad)),
                label: LocalizedStringResource("1 min load", bundle: .cpuFeature)),
            OverviewRow(
                id: "uptime", symbolName: "clock", value: model.loadAverageState.text(uptime),
                label: LocalizedStringResource("Uptime", bundle: .cpuFeature)),
            OverviewRow(
                id: "chip", symbolName: CPUMonitor.symbolName,
                value: String(localized: "\(model.topology.coreCount) cores", bundle: .module),
                label: .verbatim(model.topology.chipName)),
        ]
    }

    /// `seconds` of uptime in its two largest units, for example "6 days, 4 hr".
    static func uptimeText(_ seconds: TimeInterval, locale: Locale = .autoupdatingCurrent) -> String {
        let formatter = DateComponentsFormatter()
        var calendar = Calendar.current
        calendar.locale = locale
        formatter.calendar = calendar
        formatter.allowedUnits = [.day, .hour, .minute]
        formatter.maximumUnitCount = 2
        formatter.unitsStyle = .short
        formatter.zeroFormattingBehavior = .dropAll
        return formatter.string(from: max(seconds, 0).rounded(.down)) ?? ""
    }
}

/// The CPU's ring: a segment for each kind of core, as long as its share of the cores and filled by
/// how busy they are, with the total load in the middle.
struct CPURing: View {
    let model: CPUModel

    var body: some View {
        let load = model.displayedLoad
        RingView(
            parts: CPUCoreGroup.ringParts(CPUCoreGroup.groups(of: model)),
            valueText: model.loadState.text(load.map { Formatters.percent($0.total) }),
            label: LocalizedStringResource("CPU load", bundle: .cpuFeature),
            isAvailable: model.loadState != .unavailable)
    }
}

extension CPUCoreGroup {
    /// The segments of the ring for `groups`.
    static func ringParts(_ groups: [CPUCoreGroup]) -> [RingPart] {
        let count = groups.map(\.cores.count).reduce(0, +)
        return groups.map {
            RingPart(fraction: Double($0.cores.count) / Double(count), color: $0.color, fill: $0.load)
        }
    }
}

extension LegendItem {
    /// The same name and value without a colour.
    fileprivate var withoutDot: LegendItem { LegendItem(color: nil, label: label, value: value) }
}
