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

    /// The first shown instance of a module that has a line of the module `featureID` in its dropdown.
    func firstShownInstance(withLineOf featureID: FeatureID) -> String? {
        features.lazy.filter { $0.relatedModules.contains { $0.featureID == featureID } }
            .compactMap { self.firstShownInstance(of: $0.featureID) }.first
    }

    /// Where a module opens for its hotkey.
    enum HotkeyTarget: Equatable {
        /// The module's own dropdown, from the instance with this id.
        case item(String)
        /// The dropdown of the module named, a related one or this one, from the instance `item`.
        case related(item: String, FeatureID)

        /// The instance whose dropdown opens.
        var itemID: String {
            switch self {
            case .item(let id), .related(let id, _): id
            }
        }
    }

    /// Where the module `featureID` opens. In this order, the first that can:
    /// 1. its own dropdown, from its first shown item;
    /// 2. a related module's, when nothing of this one is shown or it isn't on this Mac;
    /// 3. its own again, at the item of a shown module that has a line of it.
    ///
    /// The GPU and Bluetooth devices were part of CPU and Battery up to 1.7.0. So a shortcut saved
    /// for either may be all that opens them (2). A clicked alert has a rule of its own
    /// (``openDropdown(for:)``).
    func hotkeyTarget(for featureID: FeatureID) -> HotkeyTarget? {
        if let id = firstShownInstance(of: featureID) { return .item(id) }
        for module in features.first(where: { $0.featureID == featureID })?.relatedModules ?? [] {
            if let id = firstShownInstance(of: module.featureID) { return .related(item: id, module.featureID) }
        }
        guard moduleOn(featureID) != nil else { return nil }
        return firstShownInstance(withLineOf: featureID).map { .related(item: $0, featureID) }
    }

    /// Whether a dropdown that shows the module `featureID` is open; its item's id.
    private func openDropdownID(showing featureID: FeatureID) -> String? {
        shownDropdownIDs.first { moduleShown(inDropdownOf: $0)?.featureID == featureID }
    }

    /// The module whose dropdown the module `featureID` opens at `target`.
    private func module(at target: HotkeyTarget, for featureID: FeatureID) -> FeatureID {
        if case .related(_, let related) = target { related } else { featureID }
    }

    /// Opens the module `featureID` at its ``hotkeyTarget(for:)``, closing any other dropdown. One
    /// that already shows it stays open. Returns false, doing nothing, when there is no target.
    func openModule(_ featureID: FeatureID) -> Bool {
        guard let target = hotkeyTarget(for: featureID) else { return false }
        let module = module(at: target, for: featureID)
        guard openDropdownID(showing: module) == nil else { return true }
        return showModule(module, atItem: target.itemID)
    }

    /// Shows the module `featureID` in the dropdown of the item `id`, opening it if it isn't open.
    /// Returns false when it can't be opened.
    func showModule(_ featureID: FeatureID, atItem id: String) -> Bool {
        guard entries[id]?.popover.isOpen == true else {
            return openDropdown(itemID: id, showing: moduleOn(featureID))
        }
        showModule(featureID, inDropdownOf: id)
        return true
    }

    /// What a module's dropdown hotkey does: closes the dropdown it opens if that is open, from any
    /// item, else opens it as ``openModule(_:)`` does. While monitoring is paused the dropdown opens
    /// on the last values, as a click does. Returns false, doing nothing, when there is no target.
    @discardableResult
    func toggleDropdown(featureID: FeatureID) -> Bool {
        guard let target = hotkeyTarget(for: featureID) else { return false }
        guard let open = openDropdownID(showing: module(at: target, for: featureID)) else {
            return openModule(featureID)
        }
        toggleDropdown(itemID: open)
        return true
    }
}
