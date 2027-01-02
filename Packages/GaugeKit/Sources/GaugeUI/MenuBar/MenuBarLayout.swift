import GaugeCore
import SwiftUI

/// One entry of the menu bar: an instance of a feature's menu bar item, with its own style
/// and options, or a spacer. See ``MenuBarInstanceID``.
@MainActor
public struct MenuBarInstance: Identifiable {
    /// What the instance shows.
    public enum Content {
        /// A copy of `item`, contributed by `feature`.
        case item(MenuBarItem, feature: any Feature)
        /// A blank gap.
        case spacer
        /// The Combined item, drawing several readings side by side (see ``CombinedLayout``).
        case combined
        /// The icon of a tool, which isn't a module's.
        case tool(any MenuBarTool)
    }

    /// The instance's id, also the key of its own settings.
    public let id: String
    public let content: Content
    /// Whether it is in the menu bar now: its module is on and what it shows is present.
    public let isShown: Bool

    /// The id of the item this is a copy of (`"spacer"` for a spacer).
    public var templateID: String { MenuBarInstanceID.templateID(of: id) }

    /// The item this is a copy of; nil for a spacer.
    public var item: MenuBarItem? {
        if case .item(let item, _) = content { item } else { nil }
    }

    /// The feature the item belongs to; nil for a spacer.
    public var feature: (any Feature)? {
        if case .item(_, let feature) = content { feature } else { nil }
    }

    /// Whether this is a spacer.
    public var isSpacer: Bool {
        if case .spacer = content { true } else { false }
    }

    /// The tool whose icon it is; nil for anything else.
    public var tool: (any MenuBarTool)? {
        if case .tool(let tool) = content { tool } else { nil }
    }

    /// Whether this is the Combined item.
    public var isCombined: Bool {
        if case .combined = content { true } else { false }
    }
}

/// Builds the menu bar's instances from the features and the saved settings, so the menu
/// bar and Settings agree on what is shown and in which order.
@MainActor
public enum MenuBarLayout {
    /// Every instance of every item of the available features (including those of modules
    /// that are off and of devices that are away, which are not shown), then the spacers,
    /// the icons of `tools` that have one (each shown while its tool is on) and, while it is on, the
    /// Combined item (shown when it has a reading to draw), in the saved menu bar order. Without a
    /// saved order they follow feature order, each item's instances in the order they were added.
    ///
    /// `choices` are applied to the saved settings, without saving them.
    public static func instances(
        features: [any Feature], settings: SettingsStore, tools: [any MenuBarTool] = [],
        choosing choices: MenuBarChoices = MenuBarChoices()
    ) -> [MenuBarInstance] {
        var instances: [MenuBarInstance] = []
        for feature in features where feature.isAvailable {
            let isModuleOn = choices.modules[feature.featureID] ?? settings.isModuleEnabled(feature.featureID)
            for item in feature.menuBarItems {
                let isItemOn =
                    choices.items[item.id] ?? settings.isEnabled(itemID: item.id, default: item.defaultEnabled)
                for id in isItemOn ? settings.savedInstanceIDs(templateID: item.id) : [] {
                    instances.append(
                        MenuBarInstance(
                            id: id, content: .item(item, feature: feature), isShown: isModuleOn && item.isPresent))
                }
            }
        }
        instances += settings.spacerIDs.map { MenuBarInstance(id: $0, content: .spacer, isShown: true) }
        for tool in tools where tool.isInMenuBar {
            instances.append(MenuBarInstance(id: tool.menuBarID, content: .tool(tool), isShown: tool.isEnabled))
        }
        if choices.isCombinedOn ?? settings.isCombinedEnabled {
            let readings = CombinedLayout.labelEntries(features: features, settings: settings, choosing: choices)
            let hasReadings = !readings.isEmpty
            instances.append(
                MenuBarInstance(id: MenuBarInstanceID.combinedID, content: .combined, isShown: hasReadings))
        }
        return ListOrder.arrange(instances, id: \.id, savedOrder: settings.menuBarOrder)
    }
}
