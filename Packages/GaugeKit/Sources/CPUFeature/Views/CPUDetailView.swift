import GaugeCore
import GaugeUI
import SwiftUI
import SystemKit

/// The CPU dropdown: the ring and the readings beside it, the graphs, the cores and the busiest
/// processes, in the user's order.
///
/// This is the reference dropdown: other modules copy its structure. ``CPUDropdown`` names the
/// sections, `SectionedDropdown` shows them, and each is a small view of its own around a shared part.
struct CPUDetailView: View {
    let model: CPUModel
    let preferences: CPUPreferences
    /// The user's section order, colours and apps row; nil for the defaults and no apps.
    var customization: DropdownCustomization?
    @Environment(\.relatedModules) private var relatedModules

    var body: some View {
        SectionedDropdown(
            customization: customization, sections: CPUDropdown.sections,
            present: CPUDropdown.present(
                hasGPU: relatedModules.summary(CPUDropdown.gpuModule.featureID) != nil,
                listsProcesses: preferences.processes.topProcessCount > 0)
        ) {
            // The value isn't drawn here: Combined shows it beside the module's name.
            DropdownHeader(
                title: CPUMonitor.displayName, context: nil,
                value: model.displayedLoad.map { Formatters.percent($0.total) }, unit: nil)
        } section: { id in
            switch id {
            case DropdownSection.overview.id:
                CPUOverview(
                    model: model, showsCoreKinds: customization?.isShown(CPUDropdown.cores.id) == false,
                    showsShares: customization?.isShown(CPUDropdown.graph.id) == false)
            case CPUDropdown.graph.id: CPUUsageSection(model: model)
            case CPUDropdown.gpu.id: RelatedModuleRow(CPUDropdown.gpuModule.featureID)
            case CPUDropdown.cores.id: CPUCoresSection(model: model, preferences: preferences)
            case CPUDropdown.loadAverage.id: CPULoadSection(model: model)
            case CPUDropdown.processes.id: processes
            default: EmptyView()
            }
        }
    }

    /// A share of one core. Not `Formatters.percent`: a process can use several, so more than 100%.
    private static let share = ProcessColumn<Double>(title: CPUMonitor.displayName) {
        $0.formatted(.percent.precision(.fractionLength(1)))
    }

    private var processes: some View {
        ProcessSection(
            title: CPUDropdown.processes.title,
            rows: Array(model.topProcesses.prefix(preferences.processes.topProcessCount)),
            columns: [Self.share], loadState: model.processesLoadState,
            emptyText: LocalizedStringResource("No processes to show", bundle: .cpuFeature),
            // Without privileges, proc_pid_rusage fails for other users' and system processes.
            note: LocalizedStringResource("Processes of other users and the system aren't shown.", bundle: .cpuFeature))
    }
}
