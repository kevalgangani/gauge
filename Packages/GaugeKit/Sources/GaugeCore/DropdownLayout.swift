import Foundation

/// One section a feature's dropdown can show, as the layout logic sees it: its id and
/// whether it is shown until the user says otherwise.
public struct DropdownSectionDefault: Sendable, Equatable {
    /// Stable id, saved in settings; never changes once shipped.
    public let id: String
    /// Whether the section is shown when the user hasn't chosen.
    public let isShownByDefault: Bool
    /// The `UserDefaults` key that already stored whether the section is shown, from an
    /// option that existed before the dropdown could be changed (Disk's "Show removable disks"…); `nil`
    /// for none. Such a section's shown flag lives only there, so both controls agree.
    public let visibilityKey: String?

    /// Creates a section description.
    public init(id: String, isShownByDefault: Bool = true, visibilityKey: String? = nil) {
        self.id = id
        self.isShownByDefault = isShownByDefault
        self.visibilityKey = visibilityKey
    }
}

/// A section in a dropdown's effective layout: its id and whether it is shown.
public struct DropdownSectionState: Sendable, Equatable, Identifiable {
    /// The section's id.
    public let id: String
    /// Whether the dropdown shows it.
    public var isShown: Bool

    /// Creates a section state.
    public init(id: String, isShown: Bool) {
        self.id = id
        self.isShown = isShown
    }
}

/// The pure rules that turn a saved dropdown layout and a feature's current sections into
/// the sections shown, in order.
public enum DropdownLayout {
    /// Merges the saved `order` and `hidden` ids with `sections`, the feature's sections in
    /// their default order.
    ///
    /// Saved ids the feature no longer has, and repeats, are dropped. A section missing from
    /// the saved order (added in a later version) goes right after the section that precedes
    /// it by default, or first, and takes its default visibility. A saved section is shown
    /// unless it is in `hidden`. With nothing saved, this is the default layout.
    public static func merge(
        order: [String]?, hidden: Set<String>, sections: [DropdownSectionDefault]
    ) -> [DropdownSectionState] {
        let known = Set(sections.map(\.id))
        var seen: Set<String> = []
        var result = (order ?? []).filter { known.contains($0) && seen.insert($0).inserted }.map {
            DropdownSectionState(id: $0, isShown: !hidden.contains($0))
        }
        for (index, section) in sections.enumerated() where !seen.contains(section.id) {
            let state = DropdownSectionState(id: section.id, isShown: section.isShownByDefault)
            let predecessor = index > 0 ? sections[index - 1].id : nil
            let position = predecessor.flatMap { id in result.firstIndex { $0.id == id } }.map { $0 + 1 } ?? 0
            result.insert(state, at: position)
            seen.insert(section.id)
        }
        return result
    }

    /// The ids of the shown sections, in order.
    public static func visibleIDs(_ states: [DropdownSectionState]) -> [String] {
        states.filter(\.isShown).map(\.id)
    }
}
