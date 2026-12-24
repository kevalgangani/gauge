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
    @Environment(\.isSummaryDetail) private var isOpenBlock

    var body: some View {
        let sections = DiskSections(volumes: model.volumes)
        let groups = DiskSections.groups(model: model, customization: customization)
        SectionedDropdown(customization: customization, sections: DiskDropdown.sections) {
            DropdownHeader(title: DiskMonitor.displayName)
        } section: { id in
            section(id, sections: sections, group: groups[id] ?? [id])
        }
        // In Combined the open block has rows too, and can't be told apart here: every view
        // forgets when its window goes.
        // A dropdown opened while monitoring is paused is never told to its feature, so it reads
        // what was never read itself.
        .task(id: hasUnread) {
            if hasUnread { await model.refreshVolumeList() }
        }
        .background {
            DropdownClosing { actions.detailDidClose() }.accessibilityHidden(true)
        }
    }

    /// Whether a list is asked for and none is here yet, or a volume in it was listed by name alone.
    /// Combined's closed block shows the startup volume alone, so it touches no other disk.
    private var hasUnread: Bool {
        (!isSummary || isOpenBlock)
            && ((model.volumes.isEmpty && model.wantsVolumeList) || !model.volumes.allSatisfy(\.isMeasured))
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
