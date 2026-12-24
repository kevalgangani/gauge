import Foundation

/// What is chosen on each feature's Dropdown tab: section order and visibility, colour overrides and
/// the apps row.
///
/// Keys: `dropdown.<feature id>.sections` (ids in order), `dropdown.<feature id>.hidden`
/// (ids hidden), `dropdown.<feature id>.color.<well id>` (`#RRGGBBAA`) and
/// `dropdown.<feature id>.apps` (bundle identifiers in order). A section with a
/// ``DropdownSectionDefault/visibilityKey`` keeps its shown flag under that key instead.
extension SettingsStore {
    /// The dropdown's sections in order with whether each is shown; see
    /// ``DropdownLayout/merge(order:hidden:sections:)``.
    public func dropdownSections(featureID: FeatureID, sections: [DropdownSectionDefault]) -> [DropdownSectionState] {
        let order = defaults.stringArray(forKey: Self.dropdownSectionsKey(featureID))
        let hidden = Set(defaults.stringArray(forKey: Self.dropdownHiddenKey(featureID)) ?? [])
        let merged = DropdownLayout.merge(order: order, hidden: hidden, sections: sections)
        let keys = Dictionary(uniqueKeysWithValues: sections.map { ($0.id, $0) })
        return merged.map { state in
            guard let section = keys[state.id], let key = section.visibilityKey else { return state }
            return DropdownSectionState(
                id: state.id, isShown: defaults.flag(forKey: key, default: section.isShownByDefault))
        }
    }

    /// Persists the dropdown's section order and visibility.
    public func setDropdownSections(
        _ states: [DropdownSectionState], featureID: FeatureID, sections: [DropdownSectionDefault]
    ) {
        let keys = Dictionary(uniqueKeysWithValues: sections.map { ($0.id, $0.visibilityKey) })
        defaults.set(states.map(\.id), forKey: Self.dropdownSectionsKey(featureID))
        var hidden: [String] = []
        for state in states {
            if let key = keys[state.id] ?? nil {
                defaults.set(state.isShown, forKey: key)
            } else if !state.isShown {
                hidden.append(state.id)
            }
        }
        defaults.set(hidden, forKey: Self.dropdownHiddenKey(featureID))
    }

    /// Shows or hides one section, keeping the order.
    public func setDropdownSectionShown(
        _ isShown: Bool, sectionID: String, featureID: FeatureID, sections: [DropdownSectionDefault]
    ) {
        let states = dropdownSections(featureID: featureID, sections: sections).map {
            $0.id == sectionID ? DropdownSectionState(id: $0.id, isShown: isShown) : $0
        }
        setDropdownSections(states, featureID: featureID, sections: sections)
    }

    /// The colour chosen for the dropdown colour `wellID`, or nil for the default.
    public func dropdownColor(featureID: FeatureID, wellID: String) -> RGBAColor? {
        defaults.string(forKey: Self.dropdownColorKey(featureID, wellID)).flatMap(RGBAColor.init(hex:))
    }

    /// Persists the colour for `wellID`; nil removes it, back to the default.
    public func setDropdownColor(_ color: RGBAColor?, featureID: FeatureID, wellID: String) {
        let key = Self.dropdownColorKey(featureID, wellID)
        if let color {
            defaults.set(color.hex, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }

    /// The bundle identifiers of the apps row, in order; nil until the user saves one, so
    /// the feature's default applies.
    public func dropdownApps(featureID: FeatureID) -> [String]? {
        defaults.stringArray(forKey: Self.dropdownAppsKey(featureID))
    }

    /// Persists the apps row, dropping repeats.
    public func setDropdownApps(_ bundleIDs: [String], featureID: FeatureID) {
        var seen: Set<String> = []
        defaults.set(bundleIDs.filter { seen.insert($0).inserted }, forKey: Self.dropdownAppsKey(featureID))
    }

    /// Forgets everything chosen for the dropdown, so its sections, the colours `wellIDs` and its
    /// apps are the defaults again.
    public func removeDropdownChoices(
        featureID: FeatureID, sections: [DropdownSectionDefault], wellIDs: [String]
    ) {
        let keys =
            [Self.dropdownSectionsKey(featureID), Self.dropdownHiddenKey(featureID), Self.dropdownAppsKey(featureID)]
            + sections.compactMap(\.visibilityKey) + wellIDs.map { Self.dropdownColorKey(featureID, $0) }
        for key in keys { defaults.removeObject(forKey: key) }
    }

    private static func dropdownSectionsKey(_ id: FeatureID) -> String { "dropdown.\(id.rawValue).sections" }

    private static func dropdownHiddenKey(_ id: FeatureID) -> String { "dropdown.\(id.rawValue).hidden" }

    private static func dropdownColorKey(_ id: FeatureID, _ wellID: String) -> String {
        "dropdown.\(id.rawValue).color.\(wellID)"
    }

    private static func dropdownAppsKey(_ id: FeatureID) -> String { "dropdown.\(id.rawValue).apps" }
}
