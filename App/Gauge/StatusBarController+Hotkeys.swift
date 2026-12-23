import AppKit
import GaugeCore

// MARK: - Dropdown hotkeys

extension StatusBarController {
    /// The module of the shown instance `id`; nil for spacers and instances not shown.
    func featureID(ofShownInstance id: String) -> FeatureID? {
        entries[id]?.feature.featureID
    }

    /// The modules whose dropdown hotkeys can do something.
    var modulesWithHotkeyTarget: Set<FeatureID> {
        Set(features.map(\.featureID).filter { hotkeyTarget(for: $0) != nil })
    }

    /// Tells ``onShownModulesChange`` which modules' hotkeys can open a dropdown and whether the
    /// Combined item is shown, after the menu bar changed.
    func reportShownModules() {
        onShownModulesChange?(modulesWithHotkeyTarget, combined != nil)
    }

    /// The module's first shown instance in menu bar order, or nil when none of its items is in the
    /// menu bar.
    func firstShownInstance(of featureID: FeatureID) -> String? {
        displayedItemIDs.first { self.featureID(ofShownInstance: $0) == featureID }
    }

    /// The dropdown a module's hotkey opens.
    enum HotkeyTarget: Equatable {
        /// The module's own, from the instance with this id.
        case item(String)
        /// That of a related module, from an instance of its own.
        case related(item: String, FeatureID)

        /// The instance whose dropdown opens.
        var itemID: String {
            switch self {
            case .item(let id), .related(let id, _): id
            }
        }
    }

    /// What a module's dropdown hotkey opens: its own dropdown, or, when it can't open one because
    /// nothing of it is shown or it isn't on this Mac, that of its first related module that can.
    ///
    /// The GPU and Bluetooth devices were part of CPU and Battery up to 1.7.0, so a shortcut saved
    /// for either may be all that opens them.
    func hotkeyTarget(for featureID: FeatureID) -> HotkeyTarget? {
        if let id = firstShownInstance(of: featureID) { return .item(id) }
        let related = features.first { $0.featureID == featureID }?.relatedModules ?? []
        return related.lazy.compactMap { module in
            self.firstShownInstance(of: module.featureID).map { .related(item: $0, module.featureID) }
        }.first
    }

    /// What a module's dropdown hotkey does: closes the dropdown of its ``hotkeyTarget(for:)`` if it
    /// is open (from any instance of that module), else opens it, closing any other dropdown first.
    /// While monitoring is paused the dropdown opens on the last values, as a click does. Returns
    /// false, doing nothing, when there is no target.
    @discardableResult
    func toggleDropdown(featureID: FeatureID) -> Bool {
        guard let target = hotkeyTarget(for: featureID)?.itemID else { return false }
        let module = self.featureID(ofShownInstance: target)
        let open = shownDropdownIDs.first { self.featureID(ofShownInstance: $0) == module }
        toggleDropdown(itemID: open ?? target)
        return true
    }
}
