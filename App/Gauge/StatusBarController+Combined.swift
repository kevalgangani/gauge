import AppKit
import GaugeCore
import GaugeUI
import SwiftUI

// MARK: - Combined item

extension StatusBarController {
    /// The readings the Combined item draws now.
    var combinedEntries: [CombinedLabelEntry] {
        CombinedLayout.labelEntries(features: features, settings: settings)
    }

    /// The features the Combined dropdown stacks now.
    var combinedDropdownFeatures: [any Feature] {
        CombinedLayout.dropdownFeatures(features: features, settings: settings)
    }

    /// Adds the Combined status item to the left of the existing ones.
    func createCombined() {
        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let entries = combinedEntries
        let hostingView = StatusItemHostingView(rootView: combinedLabel(entries, in: statusItem))
        if let button = statusItem.button {
            button.setAccessibilityLabel(String(localized: "Combined"))
            addMenu(to: button)
            hostingView.show(in: button)
        }
        let item = CombinedStatusItem(
            statusItem: statusItem, hostingView: hostingView, emptyContent: combinedContent(features: []))
        item.signature = Self.signature(entries)
        item.didShow = { [weak self, weak item] in
            guard let self, let item else { return }
            item.lifecycle.open(self.combinedDropdownFeatures, isPaused: self.pause.isPaused)
        }
        item.didClose = { [weak self, weak item] in
            guard let self, let item else { return }
            item.lifecycle.close()
            item.openBlock.close()
            item.popoverContent.content.rootView.openRow.close()
            self.stopReadingHistory(in: item.popoverContent)
            item.popoverContent.releaseDetailLater(on: self.clock)
            self.dropdownDidClose(in: item.popover)
            self.dropdownDidClose()
        }
        combined = item
        logCreation(MenuBarInstanceID.combinedID)
    }

    /// Redraws the label when its readings or their options changed; not for new readings.
    func restyleCombined() {
        guard let combined else { return }
        let entries = combinedEntries
        let signature = Self.signature(entries)
        guard signature != combined.signature else { return }
        combined.signature = signature
        combined.labelRebuilds += 1
        combined.hostingView.setLabel(combinedLabel(entries, in: combined.statusItem))
    }

    /// Takes the Combined item out of the menu bar, closing its dropdown.
    func removeCombined() {
        combined?.remove()
        if let popover = combined?.popover { dropdownDidClose(in: popover) }
        combined = nil
    }

    /// Whether the Combined dropdown is open.
    var isCombinedDropdownShown: Bool { combined?.popover.isShown == true }

    /// What the Combined hotkey does: closes the Combined dropdown if it is open, else opens
    /// it, closing any other. Returns false, doing nothing, while the Combined item isn't shown.
    @discardableResult
    func toggleCombinedDropdown() -> Bool {
        guard let button = combined?.statusItem.button, button.window != nil else { return false }
        combinedClicked(button)
        return true
    }

    func combinedClicked(_ sender: NSStatusBarButton) {
        guard let combined else { return }
        if combined.popover.isShown {
            combined.popover.performClose(sender)
            return
        }
        guard Self.hasPlace(combined.statusItem) else {
            return openOncePlaced(
                { [weak self] in self?.combined?.statusItem }, open: { [weak self] in self?.toggleCombinedDropdown() })
        }
        closeAllDropdowns(sender)
        combined.visibleHeight = sender.window?.screen?.visibleFrame.height
        combined.popoverContent.keepDetail()
        combined.popoverContent.setDropdown(combinedContent(features: combinedDropdownFeatures))
        DropdownActivation.open(with: activator) {
            combined.popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        } window: {
            combined.popover.contentViewController?.view.window
        }
    }

    /// Makes the Combined dropdown show the module `featureID`, opening it if it isn't open. Returns
    /// false, doing nothing, when there is none or it doesn't have the module.
    func openCombinedDropdown(showing featureID: FeatureID) -> Bool {
        guard let combined, let feature = combinedDropdownFeatures.first(where: { $0.featureID == featureID })
        else { return false }
        if combined.popover.isClosing {
            openOnceClosed(combined.popover) { [weak self] in _ = self?.openCombinedDropdown(showing: featureID) }
        } else if !combined.popover.isOpen {
            return toggleCombinedDropdown()
        } else if let focused = combined.lifecycle.focused, focused !== feature {
            showModuleInCombined(feature)
        }
        return true
    }

    /// Replaces the open Combined dropdown with `feature`'s full dropdown, which leads back: to
    /// `previous`, the module it was opened from, or to the Combined dropdown.
    func showModuleInCombined(_ feature: any Feature, backTo previous: (any Feature)? = nil) {
        guard let combined, combined.popover.isShown else { return }
        runModules(shownIn: combined.popover, with: feature)
        combined.lifecycle.focus(on: feature, isPaused: pause.isPaused)
        let content = dropdownContent(of: feature, in: combined.popover) { [weak self] featureID in
            guard let self, let related = self.features.first(where: { $0.featureID == featureID }) else { return }
            self.showModuleInCombined(related, backTo: feature)
        }
        let back = DropdownMenuItem.back(to: previous.map { type(of: $0).displayName } ?? "Combined") { [weak self] in
            if let previous { self?.showModuleInCombined(previous) } else { self?.returnToCombined() }
        }
        combined.popoverContent.setRootView(
            content.with {
                $0.visibleHeight = combined.visibleHeight
                $0.back = back
            })
    }

    /// Puts the blocks back in place of a module's dropdown, the open one still open.
    private func returnToCombined() {
        guard let combined, combined.popover.isShown else { return }
        let features = combinedDropdownFeatures
        let open = features.first { CombinedBlock.id(of: $0.featureID) == combined.openBlock.openID }
        combined.lifecycle.unfocus(showing: features, openBlock: open, isPaused: pause.isPaused)
        combined.popoverContent.setRootView(combinedContent(features: features))
        // The modules of the blocks run for Combined itself, one opened from them may not.
        dropdownHolds[ObjectIdentifier(combined.popover)] = nil
    }

    /// The Combined dropdown stacking `features`.
    func combinedContent(features: [any Feature]) -> PopoverContent {
        let detail = CombinedDropdownView(features: features) { [weak self] feature in
            self?.showModuleInCombined(feature)
        } blockDidOpen: { [weak self] feature in
            guard let self else { return }
            self.combined?.lifecycle.openBlock(of: feature, isPaused: self.pause.isPaused)
        }
        return PopoverContent(
            detail: AnyView(detail), visibleHeight: combined?.visibleHeight, samplingInterval: samplingInterval,
            pause: pause, warnings: warnings, openSettings: { [weak self] in self?.openSettings(at: .combined) },
            openRow: combined?.openBlock ?? DisclosureSelection(),
            dismiss: { [weak self] in self?.combined?.popover.performClose(nil) })
    }

    /// The Combined label: VoiceOver reads the button, named "Combined", with each reading
    /// joined as its value; the hosted view is hidden from it, as for module items.
    private func combinedLabel(_ entries: [CombinedLabelEntry], in statusItem: NSStatusItem) -> AnyView {
        AnyView(
            PauseEnvironment(pause: pause) {
                CombinedMenuBarLabel(
                    entries: entries, followsStyleOverride: true,
                    onValueChange: { [weak statusItem] value in
                        statusItem?.button?.setAccessibilityValue(value)
                    })
            }
            .environment(\.warningStates, warnings)
            .accessibilityHidden(true)
            .fixedSize()
            .padding(.horizontal, Self.labelPadding)
            .frame(maxHeight: .infinity)
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { [weak statusItem] width in
                statusItem?.length = width
            })
    }

    private static func signature(_ entries: [CombinedLabelEntry]) -> [CombinedSignature] {
        entries.map { CombinedSignature(id: $0.id, options: $0.options) }
    }
}
