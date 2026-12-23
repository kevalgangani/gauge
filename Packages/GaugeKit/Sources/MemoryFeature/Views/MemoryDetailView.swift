import GaugeCore
import GaugeUI
import SwiftUI
import SystemKit

/// The Memory dropdown: the overview, usage history, breakdown, paging rates, the largest processes
/// and the apps row, in the order the user chose.
struct MemoryDetailView: View {
    let model: MemoryModel
    let preferences: MemoryPreferences
    /// The user's section order, colours and apps row; nil for the defaults and no apps.
    let customization: DropdownCustomization?

    private var usage: MemoryUsage? { model.displayedUsage }
    /// Loading until the first sample arrives; unavailable only on a failed read.
    private var loadState: LoadState { LoadState(status: model.status, hasData: usage != nil) }
    private var processCount: Int { preferences.processes.topProcessCount }

    var body: some View {
        SectionedDropdown(
            customization: customization, sections: MemoryDropdown.sections, present: present
        ) {
            DropdownHeader(
                title: MemoryMonitor.displayName, context: nil,
                value: usage.map { Formatters.percent($0.usedFraction) }, unit: nil,
                isLoading: loadState == .loading)
        } section: { id in
            section(id)
        }
    }

    /// Every Mac has all of these; the process list only when it has rows to hold.
    private var present: Set<String> {
        let always = [
            DropdownSection.overview.id, MemoryDropdown.historyID, MemoryDropdown.breakdownID, MemoryDropdown.pagesID,
        ]
        return Set(always + (processCount > 0 ? [MemoryDropdown.processesID] : []))
    }

    @ViewBuilder private func section(_ id: String) -> some View {
        switch id {
        case DropdownSection.overview.id: MemoryOverview(model: model, loadState: loadState)
        case MemoryDropdown.historyID:
            MemoryHistory(
                history: model.usageHistory.elements, usage: usage, loadState: loadState,
                showsLegend: !(customization?.visibleSectionIDs.contains(MemoryDropdown.breakdownID) ?? true))
        case MemoryDropdown.breakdownID: MemoryBreakdown(usage: usage, loadState: loadState)
        case MemoryDropdown.pagesID: MemoryPages(model: model)
        case MemoryDropdown.processesID: processes
        default: EmptyView()
        }
    }

    private var processes: some View {
        let column = ProcessColumn<UInt64>(title: LocalizedStringResource("Memory", bundle: .memoryFeature)) {
            memoryText($0)
        }
        return ProcessSection(
            title: LocalizedStringResource("Top processes", bundle: .memoryFeature),
            rows: Array(model.topProcesses.prefix(processCount)),
            columns: [column],
            loadState: model.processesLoadState,
            emptyText: LocalizedStringResource("No processes to show", bundle: .memoryFeature),
            // Without privileges, proc_pid_rusage fails for other users' and system processes.
            note: LocalizedStringResource(
                "Processes of other users and the system aren't shown.", bundle: .memoryFeature))
    }
}

/// App, wired and compressed memory, stacked over time: the top of the stack is memory used. Longer
/// ranges show the recorded total.
private struct MemoryHistory: View {
    let history: [MemoryUsage]
    let usage: MemoryUsage?
    let loadState: LoadState
    /// Whether the graph says what its colours are: the breakdown, which does, is hidden.
    let showsLegend: Bool
    @Environment(\.dropdownPalette) private var palette

    var body: some View {
        HistorySection(
            title: LocalizedStringResource("Usage history", bundle: .memoryFeature),
            graph: .parts(
                MemoryPart.series(for: history, palette: palette), legend: legend, range: 0...1, stacked: true,
                format: { Formatters.percent($0) }, recordedAs: MemoryDropdown.historyChart),
            label: LocalizedStringResource("Memory history", bundle: .memoryFeature), isAvailable: usage != nil)
    }

    /// Each part's share of the Mac's memory, and what is free.
    private var legend: [LegendItem] {
        guard showsLegend else { return [] }
        let shares = usage.flatMap(MemoryShares.init)
        func value(_ percent: Int?) -> String {
            loadState.text(percent.map { Formatters.percent(Double($0) / 100) })
        }
        let percents = [shares?.app, shares?.wired, shares?.compressed]
        let parts = zip(MemoryPart.allCases, percents).map { part, percent in
            LegendItem(color: palette.color(part.well), label: part.well.title, value: value(percent))
        }
        let free = LocalizedStringResource("Free", bundle: .memoryFeature)
        return parts + [LegendItem(color: nil, label: free, value: value(shares?.free))]
    }
}

/// Pages read in from disk and written out to disk per second.
private struct MemoryPages: View {
    let model: MemoryModel

    var body: some View {
        let rates = model.displayedPageRates
        // The rates need two samples.
        let state = LoadState(status: model.status, hasData: model.pageRates != nil)
        Tile(title: LocalizedStringResource("Pages", bundle: .memoryFeature)) {
            PairRow(
                (
                    LocalizedStringResource("Page-ins", bundle: .memoryFeature),
                    state.text(rates.map { rateText($0.pageInsPerSecond) })
                ),
                (
                    LocalizedStringResource("Page-outs", bundle: .memoryFeature),
                    state.text(rates.map { rateText($0.pageOutsPerSecond) })
                ))
        }
    }

    /// Whole pages per second, for example "30/s".
    private func rateText(_ pagesPerSecond: Double) -> String {
        let count = max(pagesPerSecond, 0).formatted(.number.precision(.fractionLength(0)))
        return String(localized: "\(count)/s", bundle: .module)
    }
}
