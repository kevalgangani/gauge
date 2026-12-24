import GaugeCore
import SwiftUI

/// One reading of the Combined item, resolved: which item it shows, from which feature, and how.
@MainActor
public struct CombinedLabelEntry: Identifiable {
    /// The entry's id, `"<template id>:<style>"`.
    public let id: String
    /// The saved entry.
    public let entry: CombinedEntry
    /// The item it is a reading of.
    public let item: MenuBarItem
    /// The feature the item belongs to.
    public let feature: any Feature
    /// The entry's style and look, with the item's shared warning.
    public let options: MenuBarOptions

    /// Creates a resolved entry.
    public init(entry: CombinedEntry, item: MenuBarItem, feature: any Feature, options: MenuBarOptions) {
        self.id = entry.id
        self.entry = entry
        self.item = item
        self.feature = feature
        self.options = options
    }
}

/// Builds the Combined item (``MenuBarInstanceID/combinedID``) from the features and the saved
/// settings: the readings it draws side by side, the modules its dropdown stacks and the
/// features that must run for it. It is independent of the modules' own instances, but a
/// module that is off takes no part in it.
@MainActor
public enum CombinedLayout {
    /// The items the user can add, by module: those that are present, of the available features whose
    /// module is on, in feature order. Modules with none are left out.
    public static func addableItems(
        features: [any Feature], settings: SettingsStore
    ) -> [(feature: any Feature, items: [MenuBarItem])] {
        modulesOn(features, settings).compactMap { feature in
            let items = feature.menuBarItems.filter(\.isPresent)
            return items.isEmpty ? nil : (feature, items)
        }
    }

    /// The most readings ``starterEntries(features:settings:)`` picks.
    public static let starterLimit = 3

    /// The readings Combined starts with when it is turned on with none chosen, so it has
    /// something to draw: of each available module that is on, the first present item that
    /// the menu bar shows by default, in its default style, in feature order,
    /// at most ``starterLimit``. When no module that is on has such an item, any first item
    /// does, as the Combined item would otherwise be on but absent from the menu bar.
    public static func starterEntries(
        features: [any Feature], settings: SettingsStore, choosing choices: MenuBarChoices = MenuBarChoices()
    ) -> [CombinedEntry] {
        let modules = modulesOn(features, settings, choices)
        let preferred = starters(modules) { $0.defaultEnabled }
        return preferred.isEmpty ? starters(modules) { _ in true } : preferred
    }

    private static func starters(
        _ modules: [any Feature], where isWanted: (MenuBarItem) -> Bool
    ) -> [CombinedEntry] {
        let entries = modules.compactMap { feature in
            feature.menuBarItems.first { $0.isPresent && isWanted($0) }.map { item in
                CombinedEntry(templateID: item.id, style: item.resolvedStyle(nil))
            }
        }
        return Array(entries.prefix(starterLimit))
    }

    /// The saved readings, left to right, whose item exists and belongs to a module that is on,
    /// also those that aren't present now, such as an ejected disk. A style the item doesn't
    /// support resolves to its default.
    public static func readings(features: [any Feature], settings: SettingsStore) -> [CombinedLabelEntry] {
        resolve(settings.combinedEntries, modulesOn(features, settings), settings)
    }

    /// The readings to draw: the present ones of ``readings(features:settings:)``.
    ///
    /// With `choices` that turn Combined on, those it will have then: with none saved, the ones it
    /// starts with.
    public static func labelEntries(
        features: [any Feature], settings: SettingsStore, choosing choices: MenuBarChoices = MenuBarChoices()
    ) -> [CombinedLabelEntry] {
        var entries = settings.combinedEntries
        if entries.isEmpty, choices.isCombinedOn == true {
            entries = starterEntries(features: features, settings: settings, choosing: choices)
        }
        return resolve(entries, modulesOn(features, settings, choices), settings).filter(\.item.isPresent)
    }

    /// The module ids the dropdown stacks: the saved ones, or the modules of the saved
    /// readings in their order. Not filtered; see ``dropdownFeatures(features:settings:)``.
    public static func dropdownModuleIDs(features: [any Feature], settings: SettingsStore) -> [FeatureID] {
        if let saved = settings.combinedDropdownModules { return saved }
        let items = itemsByID(features.filter(\.isAvailable))
        var seen: Set<FeatureID> = []
        return settings.combinedEntries.compactMap { items[$0.templateID]?.feature.featureID }
            .filter { seen.insert($0).inserted }
    }

    /// The features the dropdown stacks, top to bottom: available, with their module on.
    public static func dropdownFeatures(features: [any Feature], settings: SettingsStore) -> [any Feature] {
        let available = modulesOn(features, settings)
        return dropdownModuleIDs(features: features, settings: settings).compactMap { id in
            available.first { $0.featureID == id }
        }
    }

    /// The features the Combined item needs running, whether or not they have instances of
    /// their own: those of its readings and of its dropdown. Empty while it is off. A reading's feature
    /// runs while what it shows is away, or it wouldn't notice that come back.
    public static func featureIDsToRun(features: [any Feature], settings: SettingsStore) -> Set<FeatureID> {
        guard settings.isCombinedEnabled else { return [] }
        let label = readings(features: features, settings: settings).map(\.feature.featureID)
        let dropdown = dropdownFeatures(features: features, settings: settings).map(\.featureID)
        return Set(label + dropdown)
    }

    /// What VoiceOver reads as the item's value: each reading's item title and spoken value,
    /// for example "CPU 38%, Memory 61%".
    public static func accessibilityValue(_ entries: [CombinedLabelEntry]) -> String {
        entries.map { entry in
            let title = String(localized: entry.item.title)
            let value = MenuBarLabel.accessibilityValueText(for: entry.item.reading())
            return String(localized: "\(title) \(value)", bundle: .module)
        }
        .formatted(.list(type: .and, width: .narrow))
    }

    private static func modulesOn(
        _ features: [any Feature], _ settings: SettingsStore, _ choices: MenuBarChoices = MenuBarChoices()
    ) -> [any Feature] {
        features.filter {
            $0.isAvailable && (choices.modules[$0.featureID] ?? settings.isModuleEnabled($0.featureID))
        }
    }

    private static func itemsByID(_ features: [any Feature]) -> [String: (item: MenuBarItem, feature: any Feature)] {
        var items: [String: (item: MenuBarItem, feature: any Feature)] = [:]
        for feature in features {
            for item in feature.menuBarItems where items[item.id] == nil {
                items[item.id] = (item, feature)
            }
        }
        return items
    }

    /// `entries` with their items, without those that none of `features` has.
    private static func resolve(
        _ entries: [CombinedEntry], _ features: [any Feature], _ settings: SettingsStore
    ) -> [CombinedLabelEntry] {
        let items = itemsByID(features)
        return entries.compactMap { entry in
            guard let (item, feature) = items[entry.templateID] else { return nil }
            return CombinedLabelEntry(
                entry: entry, item: item, feature: feature, options: item.combinedOptions(entry, in: settings))
        }
    }
}

extension MenuBarItem {
    /// The options of the Combined reading `entry` of this item: its own style, value and
    /// look, and the warning every instance of the item shares.
    public func combinedOptions(_ entry: CombinedEntry, in settings: SettingsStore) -> MenuBarOptions {
        var options = options(in: settings)
        options.style = resolvedStyle(entry.style)
        options.showValue = settings.combinedShowValue(entryID: entry.id)
        options.appearance = settings.combinedAppearance(entryID: entry.id)
        return options
    }
}

/// The Combined item's label: each reading's live ``MenuBarLabel`` side by side, 6 pt apart,
/// each red past its own warning.
public struct CombinedMenuBarLabel: View {
    private let entries: [CombinedLabelEntry]
    private let followsStyleOverride: Bool
    private let onValueChange: (@MainActor (String) -> Void)?

    /// The gap between readings.
    public static let spacing: CGFloat = 6

    /// Creates the label. `onValueChange` gets the spoken value (``CombinedLayout/accessibilityValue(_:)``)
    /// first and whenever it changes; `followsStyleOverride` as in ``LiveMenuBarLabel``.
    public init(
        entries: [CombinedLabelEntry], followsStyleOverride: Bool = false,
        onValueChange: (@MainActor (String) -> Void)? = nil
    ) {
        self.entries = entries
        self.followsStyleOverride = followsStyleOverride
        self.onValueChange = onValueChange
    }

    /// The readings, side by side.
    public var body: some View {
        let value = onValueChange == nil ? "" : CombinedLayout.accessibilityValue(entries)
        HStack(spacing: Self.spacing) {
            ForEach(entries) { entry in
                LiveMenuBarLabel(item: entry.item, options: entry.options, followsStyleOverride: followsStyleOverride)
            }
        }
        .onChange(of: value, initial: true) { _, new in onValueChange?(new) }
    }
}
