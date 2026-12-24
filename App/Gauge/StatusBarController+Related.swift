import AppKit
import GaugeCore
import GaugeUI

// MARK: - Dropdown content and related modules

extension StatusBarController {
    /// The dropdown of `feature`, for the item `itemID` or as a whole, to show in `popover`.
    ///
    /// - Parameter openModule: Shows a related module in place of this one.
    func dropdownContent(
        of feature: any Feature, itemID: String? = nil, in popover: NSPopover,
        openModule: @escaping @MainActor (FeatureID) -> Void
    ) -> PopoverContent {
        let featureID = feature.featureID
        return PopoverContent(
            detail: itemID.map(feature.detailView(for:)) ?? feature.detailView,
            command: (itemID.map(feature.menuItems(for:)) ?? feature.menuItems).first,
            history: historySource(for: feature), samplingInterval: samplingInterval, pause: pause,
            warnings: warnings,
            related: RelatedModulesAction(
                summary: { [weak self] in self?.relatedSummary(of: $0) }, open: openModule),
            openSettings: { [weak self] in self?.openSettings(at: .module(featureID)) },
            dismiss: { [weak popover] in popover?.performClose(nil) })
    }

    /// The dropdown an item opens: its own module's.
    func ownContent(of feature: any Feature, itemID: String, in popover: NSPopover) -> PopoverContent {
        dropdownContent(of: feature, itemID: itemID, in: popover) { [weak self, weak popover] featureID in
            guard let self, let id = self.entries.first(where: { $0.value.popover === popover })?.key else { return }
            self.showModule(featureID, inDropdownOf: id)
        }
    }

    /// The module `featureID` if it can be shown: available on this Mac and turned on.
    func moduleOn(_ featureID: FeatureID) -> (any Feature)? {
        features.first {
            $0.featureID == featureID && $0.isAvailable && settings.isModuleEnabled(featureID)
        }
    }

    /// What another module's dropdown shows of `featureID`: nothing when it is off or not on this
    /// Mac, nor while it has no value, such as Bluetooth with nothing connected.
    func relatedSummary(of featureID: FeatureID) -> RelatedSummary? {
        guard let feature = moduleOn(featureID), let value = feature.relatedValue else { return nil }
        return RelatedSummary(
            title: type(of: feature).displayName, symbolName: type(of: feature).symbolName, value: value)
    }

    /// The module the dropdown of the item `instanceID` shows, or would show when it opens.
    func moduleShown(inDropdownOf instanceID: String) -> (any Feature)? {
        otherModulesShown[instanceID] ?? entries[instanceID]?.feature
    }

    /// Replaces what the open dropdown of the item `instanceID` shows with the module `featureID`.
    /// The next click on the item shows its own module again.
    func showModule(_ featureID: FeatureID, inDropdownOf instanceID: String) {
        guard let entry = entries[instanceID], entry.popover.isShown, let feature = moduleOn(featureID),
            feature !== moduleShown(inDropdownOf: instanceID)
        else { return }
        runModules(shownIn: entry.popover, with: feature)
        tellDetail(of: entry.popover, shows: feature)
        setModule(feature, inDropdownOf: instanceID)
    }

    /// Puts `feature`'s dropdown into that of the item `instanceID`.
    func setModule(_ feature: any Feature, inDropdownOf instanceID: String) {
        guard let entry = entries[instanceID] else { return }
        let isOwn = feature === entry.feature
        let content =
            isOwn
            ? ownContent(of: feature, itemID: entry.itemID, in: entry.popover)
            : dropdownContent(of: feature, in: entry.popover) { [weak self] in
                self?.showModule($0, inDropdownOf: instanceID)
            }
        let visibleHeight = entry.popoverContent.content.rootView.visibleHeight
        entry.popoverContent.setDropdown(content.with { $0.visibleHeight = visibleHeight })
        otherModulesShown[instanceID] = isOwn ? nil : feature
    }

    /// Lets go of what the closed dropdown of the item `instanceID` showed. The next opening builds
    /// its own module's, or the one asked for.
    func releaseDropdown(of instanceID: String) {
        guard let entry = entries[instanceID], !entry.popover.isShown else { return }
        otherModulesShown[instanceID] = nil
        entry.popoverContent.releaseDetail()
    }

    // MARK: Running and telling features

    /// Runs `feature` and the modules its dropdown has a line of until `popover` closes, even those
    /// with nothing in the menu bar.
    func runModules(shownIn popover: NSPopover, with feature: any Feature) {
        // The new hold comes before the old one goes, so a module in both isn't stopped in between.
        dropdownHolds[ObjectIdentifier(popover)] = holdDropdown(of: feature)
    }

    /// Runs `feature` and the modules its dropdown has a line of until the returned hold is let go;
    /// `onlyToLook` for a preview of the dropdown.
    func holdDropdown(of feature: any Feature, onlyToLook: Bool = false) -> ModuleHold {
        holdRunning(
            Set([feature.featureID] + feature.relatedModules.map(\.featureID)), onlyToLook: onlyToLook)
    }

    /// Tells `feature` that `popover` shows its dropdown, and the one it showed before that it no
    /// longer does. Each hears either once, however often macOS reports the popover.
    func tellDetail(of popover: NSPopover, shows feature: any Feature) {
        let key = ObjectIdentifier(popover)
        let previous = openDetails[key]
        guard previous !== feature else { return }
        let hears = feature.hearsOfItsDropdown(isPaused: pause.isPaused)
        openDetails[key] = hears ? feature : nil
        if hears { feature.detailDidOpen() }
        previous?.detailDidClose()
    }

    /// Tells the feature `popover` showed that its dropdown closed, and lets go of the modules it
    /// kept running.
    func dropdownDidClose(in popover: NSPopover) {
        openDetails.removeValue(forKey: ObjectIdentifier(popover))?.detailDidClose()
        dropdownHolds[ObjectIdentifier(popover)] = nil
    }
}
