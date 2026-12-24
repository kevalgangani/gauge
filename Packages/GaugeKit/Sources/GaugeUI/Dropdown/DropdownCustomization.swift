import GaugeCore
import Observation
import SwiftUI

/// A part of a feature's dropdown the user can show, hide and move in Settings.
public struct DropdownSection: Identifiable, Sendable {
    /// Stable id, saved in settings; never changes once shipped.
    public let id: String
    /// The section's name in Settings.
    public let title: LocalizedStringResource
    /// A line below the name in Settings; nil for none. It can link to another tab of the feature's
    /// page: `"Choose cities and time zones in [Options](tab:options)."` (see
    /// ``SettingsTab/init(link:)``).
    public let note: LocalizedStringResource?
    /// Whether the section is shown until the user hides it.
    public let isShownByDefault: Bool
    /// The key of an older option that already stored whether the section is shown; see
    /// ``DropdownSectionDefault/visibilityKey``.
    public let visibilityKey: String?
    /// Whether the module's block in the Combined dropdown shows the section once it is opened: its main
    /// graph and its busiest processes, which then draw themselves in short. Few people want more there;
    /// a button leads to the whole dropdown.
    public let isInCombined: Bool

    /// Creates a section.
    public init(
        id: String, title: LocalizedStringResource, note: LocalizedStringResource? = nil,
        isShownByDefault: Bool = true, visibilityKey: String? = nil, isInCombined: Bool = false
    ) {
        self.id = id
        self.title = title
        self.note = note
        self.isShownByDefault = isShownByDefault
        self.visibilityKey = visibilityKey
        self.isInCombined = isInCombined
    }

    /// The apps row, the last section of every dropdown that has one.
    public static let apps = DropdownSection(
        id: appsID, title: LocalizedStringResource("App shortcuts", bundle: .gaugeUI))

    /// The apps row's id.
    public static let appsID = "apps"

    /// The section as the layout logic sees it.
    public var layoutDefault: DropdownSectionDefault {
        DropdownSectionDefault(id: id, isShownByDefault: isShownByDefault, visibilityKey: visibilityKey)
    }
}

/// A colour of a feature's dropdown the user can change in Settings.
public struct DropdownColorWell: Identifiable, Sendable {
    /// Stable id, saved in settings; never changes once shipped.
    public let id: String
    /// The colour's name in Settings, for example "User".
    public let title: LocalizedStringResource
    /// The colour used until the user picks another, from ``GaugeColor``.
    public let defaultColor: Color

    /// Creates a colour well.
    public init(id: String, title: LocalizedStringResource, defaultColor: Color) {
        self.id = id
        self.title = title
        self.defaultColor = defaultColor
    }

    /// The tiles' titles, drawn in the secondary label colour by default.
    public static let sectionTitles = DropdownColorWell(
        id: sectionTitlesID, title: LocalizedStringResource("Section titles", bundle: .gaugeUI),
        defaultColor: .secondary)

    /// The section titles' id.
    public static let sectionTitlesID = "sectionTitles"
}

/// The colours a dropdown draws with: the user's choice or the well's default.
public struct DropdownPalette: Sendable {
    /// The user's colours, by well id.
    public let overrides: [String: RGBAColor]

    /// Creates a palette with `overrides`.
    public init(overrides: [String: RGBAColor] = [:]) {
        self.overrides = overrides
    }

    /// The colour for `well`: the user's, else its default.
    public func color(_ well: DropdownColorWell) -> Color {
        overrides[well.id]?.color ?? well.defaultColor
    }

    /// The colour for the well with `id` when the user picked one; nil for the default.
    public func override(_ id: String) -> Color? { overrides[id]?.color }
}

extension EnvironmentValues {
    /// The colours of the dropdown being drawn; ``DropdownContainer`` and the tiles read it.
    @Entry public var dropdownPalette = DropdownPalette()
}

/// One feature's dropdown layout, colours and apps row, read from ``SettingsStore`` and kept
/// current. The Dropdown tab of the feature's Settings page changes it: each change is saved at
/// once, and only what changed, and the feature's dropdown observes it, so an open one follows.
@MainActor
@Observable
public final class DropdownCustomization {
    /// The feature this belongs to.
    public let featureID: FeatureID
    /// The sections in their default order.
    public let sections: [DropdownSection]
    /// The colours the user can change.
    public let colorWells: [DropdownColorWell]
    /// The apps row until the user saves one.
    public let defaultApps: [String]

    /// The sections in order, with whether each is shown.
    public private(set) var sectionStates: [DropdownSectionState]
    /// The colours in use.
    public private(set) var palette: DropdownPalette
    /// The apps row's bundle identifiers, in order.
    public private(set) var apps: [String]

    /// Called after the sections or their order changed, for a feature that reads something only while
    /// its section shows. Views observe ``sectionStates`` instead.
    @ObservationIgnored public var onSectionsChange: (@MainActor () -> Void)?

    @ObservationIgnored private let settings: SettingsStore
    @ObservationIgnored private let present: @MainActor () -> Set<String>

    /// Reads the feature's choices from `settings`.
    ///
    /// - Parameters:
    ///   - featureID: The feature this belongs to.
    ///   - sections: Its sections in their default order.
    ///   - colorWells: The colours the user can change.
    ///   - defaultApps: The apps row until the user saves one.
    ///   - settings: Where the choices are saved.
    ///   - present: The ids of the sections with something in them now; see ``presentSections``. Called
    ///     while drawing, so it reads only what views can observe. The apps row needs no entry.
    public init(
        featureID: FeatureID, sections: [DropdownSection], colorWells: [DropdownColorWell],
        defaultApps: [String] = [], settings: SettingsStore = SettingsStore(),
        present: @escaping @MainActor () -> Set<String>
    ) {
        self.present = present
        self.featureID = featureID
        self.sections = sections
        self.colorWells = colorWells
        self.defaultApps = defaultApps
        self.settings = settings
        self.sectionStates = []
        self.palette = DropdownPalette()
        self.apps = []
        reload()
    }

    private var layoutDefaults: [DropdownSectionDefault] { sections.map(\.layoutDefault) }

    /// Reads everything again from the store.
    public func reload() {
        let sections = settings.dropdownSections(featureID: featureID, sections: layoutDefaults)
        let colors = colorWells.reduce(into: [String: RGBAColor]()) { result, well in
            result[well.id] = settings.dropdownColor(featureID: featureID, wellID: well.id)
        }
        let apps = settings.dropdownApps(featureID: featureID) ?? defaultApps
        let sectionsChanged = sectionStates != sections
        if sectionsChanged { sectionStates = sections }
        if palette.overrides != colors { palette = DropdownPalette(overrides: colors) }
        if self.apps != apps { self.apps = apps }
        if sectionsChanged { onSectionsChange?() }
    }

    /// The ids of the sections that have something in them on this Mac now, whether the user shows them or
    /// not: a list of processes set to None hasn't, nor have the fans of a Mac without any.
    ///
    /// The feature says it here once. Its dropdown leaves the others out, and its block of the Combined
    /// dropdown doesn't open to nothing.
    public var presentSections: Set<String> { present() }

    /// Whether the section `id` is shown and has something in it, so what it lists is worth reading.
    public func hasContent(_ id: String) -> Bool {
        isShown(id) && presentSections.contains(id)
    }

    /// The ids of the shown sections, in order.
    public var visibleSectionIDs: [String] { DropdownLayout.visibleIDs(sectionStates) }

    /// Whether the section `id` is shown.
    public func isShown(_ id: String) -> Bool {
        sectionStates.first { $0.id == id }?.isShown ?? false
    }

    /// Shows or hides one section.
    public func setShown(_ isShown: Bool, sectionID: String) {
        settings.setDropdownSectionShown(isShown, sectionID: sectionID, featureID: featureID, sections: layoutDefaults)
        reload()
    }

    /// A binding to whether the section `id` is shown, saving at once.
    public func shownBinding(_ id: String) -> Binding<Bool> {
        Binding(get: { self.isShown(id) }, set: { self.setShown($0, sectionID: id) })
    }

    /// Puts the sections in the order of `ids`; each stays shown or hidden. Sections `ids` leaves
    /// out follow in their present order.
    public func setOrder(_ ids: [String]) {
        settings.setDropdownSections(
            MenuBarOrder.arrange(sectionStates, id: \.id, savedOrder: ids), featureID: featureID,
            sections: layoutDefaults)
        reload()
    }

    /// Draws the colour `wellID` in `color`; nil goes back to its default.
    public func setColor(_ color: RGBAColor?, wellID: String) {
        settings.setDropdownColor(color, featureID: featureID, wellID: wellID)
        reload()
    }

    /// Lists the apps with these bundle identifiers in the apps row.
    public func setApps(_ ids: [String]) {
        settings.setDropdownApps(ids, featureID: featureID)
        reload()
    }

    /// Adds the apps at `urls` to the end of the apps row, except those that are in it already or
    /// aren't in an Applications folder.
    public func addApps(at urls: [URL], resolver: any ApplicationResolving = WorkspaceApplications()) {
        let added = urls.filter(Self.isInApplicationsFolder).compactMap(resolver.bundleID(ofAppAt:))
        guard added.contains(where: { !apps.contains($0) }) else { return }
        setApps(apps + added)
    }

    /// /Applications and macOS's own apps, which Finder shows in it.
    private static func isInApplicationsFolder(_ url: URL) -> Bool {
        let path = url.standardizedFileURL.path(percentEncoded: false)
        return url.pathExtension == "app"
            && ["/Applications/", "/System/Applications/"].contains { path.hasPrefix($0) }
    }

    /// Whether the user has changed nothing, so there is nothing to reset.
    public var isStandard: Bool {
        sectionStates == DropdownLayout.merge(order: nil, hidden: [], sections: layoutDefaults)
            && palette.overrides.isEmpty && apps == defaultApps
    }

    /// Puts the sections, colours and apps back to what a new user has.
    public func resetToStandard() {
        settings.removeDropdownChoices(
            featureID: featureID, sections: layoutDefaults, wellIDs: colorWells.map(\.id))
        reload()
    }

    /// The colour for `well`.
    public func color(_ well: DropdownColorWell) -> Color { palette.color(well) }
}
