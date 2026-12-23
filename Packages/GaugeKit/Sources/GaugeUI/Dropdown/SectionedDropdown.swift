import GaugeCore
import SwiftUI

/// A module's whole dropdown: its header, and its sections in the order, with the colours and the
/// apps row the user chose in Edit Dropdown.
///
/// It draws the apps row itself and owns which ``DisclosureRow`` is open. That choice has to live
/// here, above ``DropdownContainer``: the container lays the sections out twice, as they are and in
/// a scroll view, and state inside a section would be lost when it changes from one to the other.
public struct SectionedDropdown<Header: View, Section: View>: View {
    private let customization: DropdownCustomization?
    private let sections: [DropdownSection]
    private let present: Set<String>
    private let header: Header
    private let section: (String) -> Section
    @State private var ownSelection = DisclosureSelection()
    @Environment(\.disclosureSelection) private var givenSelection
    @Environment(\.isDropdownSummary) private var isSummary
    @Environment(\.isSummaryDetail) private var isDetail

    /// Creates a dropdown.
    ///
    /// - Parameters:
    ///   - customization: The user's choices; `nil` for a dropdown that can't be edited, which shows
    ///     every section that is on by default.
    ///   - sections: Every section, in the default order.
    ///   - present: The ids of the sections with something to show now. The apps row needs no entry.
    ///   - header: Usually a ``DropdownHeader``.
    ///   - section: Draws the section with an id, usually as a ``Tile`` or an ``OverviewSection``.
    public init(
        customization: DropdownCustomization?, sections: [DropdownSection], present: Set<String>,
        @ViewBuilder header: () -> Header, @ViewBuilder section: @escaping (String) -> Section
    ) {
        self.customization = customization
        self.sections = sections
        self.present = present
        self.header = header()
        self.section = section
    }

    /// The ids of the sections to show: those of `order` that are `present`, and the apps row when it
    /// `hasApps`. A summary shows only the overview, wherever the user put it and even when they hid it
    /// in the module's own dropdown; without one the first of the others.
    static func visible(order: [String], present: Set<String>, hasApps: Bool, isSummary: Bool) -> [String] {
        let overview = DropdownSection.overview.id
        if isSummary, present.contains(overview) { return [overview] }
        let shown = order.filter { $0 == DropdownSection.appsID ? hasApps : present.contains($0) }
        return DropdownSummary.tiles(shown, isSummary: isSummary)
    }

    private var apps: [String] { customization?.apps ?? [] }

    private var visibleIDs: [String] {
        let order = customization?.visibleSectionIDs ?? sections.filter(\.isShownByDefault).map(\.id)
        if isDetail {
            let marked = Set(sections.filter(\.isInCombined).map(\.id))
            return order.filter { marked.contains($0) && present.contains($0) }
        }
        return Self.visible(order: order, present: present, hasApps: !apps.isEmpty, isSummary: isSummary)
    }

    /// The dropdown.
    public var body: some View {
        DropdownContainer {
            header
        } content: {
            ForEach(visibleIDs, id: \.self) { id in
                if id == DropdownSection.appsID {
                    DropdownAppsTile(bundleIDs: apps)
                } else {
                    section(id)
                }
            }
        }
        .environment(\.dropdownPalette, customization?.palette ?? DropdownPalette())
        // The Combined dropdown opens a module as a whole, not the rows inside its summary.
        .environment(\.disclosureSelection, isSummary ? nil : givenSelection ?? ownSelection)
    }
}
