import GaugeCore
import GaugeUI
import SwiftUI

/// The Disk dropdown: the overview, read and write activity, the disks and those not mounted,
/// whose rows eject, disconnect and mount, and the apps row, in the order the user chose.
struct DiskDetailView: View {
    let model: DiskModel
    let actions: DiskActions
    let preferences: DiskPreferences
    let customization: DropdownCustomization
    @Environment(\.isDropdownSummary) private var isSummary

    var body: some View {
        let sections = DiskSections(volumes: model.volumes)
        let present = present(sections)
        let groups = DiskSections.groups(
            customization.visibleSectionIDs.filter {
                $0 == DropdownSection.appsID ? !customization.apps.isEmpty : present.contains($0)
            })
        // The sections of a group are drawn by its first.
        let followers = groups.values.flatMap { $0.dropFirst() }
        SectionedDropdown(
            customization: customization, sections: DiskDropdown.sections, present: present.subtracting(followers)
        ) {
            let startup = model.displayedStartupVolume
            DropdownHeader(
                title: DiskMonitor.displayName, context: nil,
                value: startup?.usedFraction.map { Formatters.percent($0) }, unit: nil,
                isLoading: model.startupLoadState == .loading)
        } section: { id in
            section(id, sections: sections, group: groups[id] ?? [id])
        }
        .background {
            // A summary has no rows, so nothing to forget.
            if !isSummary {
                DropdownClosing { actions.detailDidClose() }.accessibilityHidden(true)
            }
        }
    }

    /// The overview, activity and Disks always; the others once loaded and only when they list
    /// something.
    private func present(_ sections: DiskSections) -> Set<String> {
        var present: Set = [DropdownSection.overview.id, DiskDropdown.activityID, DiskDropdown.volumesID]
        guard model.volumesLoadState != .loading else { return present }
        if !sections.removable.isEmpty { present.insert(DiskDropdown.removableID) }
        if !sections.network.isEmpty { present.insert(DiskDropdown.networkID) }
        if !model.unmountedVolumes.isEmpty { present.insert(DiskDropdown.notMountedID) }
        return present
    }

    @ViewBuilder private func section(_ id: String, sections: DiskSections, group: [String]) -> some View {
        switch id {
        case DropdownSection.overview.id: DiskOverview(model: model)
        case DiskDropdown.activityID:
            DiskActivity(
                model: model, mode: preferences.activityMode,
                showsRates: !customization.visibleSectionIDs.contains(DropdownSection.overview.id))
        case DiskDropdown.notMountedID:
            DiskNotMountedSection(volumes: model.unmountedVolumes, actions: actions)
        default:
            DiskVolumesSection(
                title: title(of: group), volumes: group.flatMap(sections.volumes(in:)),
                loadState: model.volumesLoadState, actions: actions)
        }
    }

    /// A section on its own keeps its title; several together are the disks.
    private func title(of group: [String]) -> LocalizedStringResource {
        let id = group.count == 1 ? group[0] : DiskDropdown.volumesID
        return DiskDropdown.sections.first { $0.id == id }?.title ?? DiskMonitor.displayName
    }
}
