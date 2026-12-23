import AppKit
import GaugeCore
import GaugeUI
import HistoryKit
import OSLog
import SwiftUI

/// Shows one `NSStatusItem` per shown menu bar item instance (see ``MenuBarLayout``), each
/// opening its own dropdown (its feature's detail view for the item it is a copy of) in a
/// transient popover, and one blank fixed-width status item per spacer.
@MainActor
final class StatusBarController: NSObject, NSPopoverDelegate {
    /// A live status item and the feature it belongs to.
    struct Entry {
        let feature: any Feature
        /// The template item's id; it picks the item's dropdown and history charts. Every
        /// instance of an item opens the same dropdown.
        let itemID: String
        let statusItem: NSStatusItem
        let hostingView: StatusItemHostingView
        let popover: NSPopover
        /// The popover's content controller; its root view is refreshed before each show.
        let popoverContent: DropdownPopoverController
    }

    let features: [any Feature]
    let settings: SettingsStore
    let sampler: Sampler
    /// Entries keyed by instance id.
    private(set) var entries: [String: Entry] = [:]
    /// Spacers' status items, keyed by spacer id.
    var spacers: [String: NSStatusItem] = [:]
    /// The Combined item, while it is shown.
    var combined: CombinedStatusItem?
    /// Ids of the shown instances and spacers, left to right.
    private(set) var displayedItemIDs: [String] = []
    /// Ids of the status items created most recently, oldest first, so tests can check the
    /// order. Capped: the menu bar is rebuilt whenever a device connects or goes away.
    var creationLog: [String] = []
    /// The most ids kept in ``creationLog``.
    static let creationLogLimit = 64
    /// The features started, by id.
    var startedFeatures: Set<FeatureID> = []
    /// The features turned on while monitoring is paused, started on resume.
    var featuresWaitingForResume: Set<FeatureID> = []
    /// The modules that are on and have an alert on.
    var featuresWithAlerts: Set<FeatureID> = []
    /// Those of them that nothing in the menu bar shows.
    var featuresRunningOnlyForAlerts: Set<FeatureID> = []
    /// Whether the shown items changed while a dropdown was open, to rebuild once it closes.
    private var isRebuildPending = false
    /// Shown only while no feature item is, so Settings and Quit stay reachable.
    private var fallback: FallbackStatusItem?
    private let settingsOpener = SettingsOpener()
    let activator: any DropdownActivating
    /// Hosts `SettingsOpenerView`; it lives in whichever status item button exists.
    private let settingsHelper: NSHostingView<SettingsOpenerView>
    /// Called after the menu bar reloads because a feature's items changed on their own,
    /// so Settings can list them too.
    var onItemsChange: (@MainActor () -> Void)?
    /// Called after every reload with the modules that have a shown instance and whether the
    /// Combined item is shown, so only their dropdown hotkeys are registered.
    var onShownModulesChange: (@MainActor (Set<FeatureID>, Bool) -> Void)?
    /// Records history; nil when the dropdowns never show it.
    let historyRecorder: HistoryRecorder?
    /// The range picked in any history popover, kept for the session.
    let historySelection = HistoryRangeSelection()
    /// Which items are past their warning limit, shared by every label, Settings and alerts.
    let warnings = WarningStates()
    /// Pause Monitoring, shared by every dropdown's menu and Settings.
    let pause: MonitoringPause
    /// Called when monitoring resumes, before the first tick.
    var onResume: (@MainActor () -> Void)?
    /// The popovers whose feature was told `detailDidOpen()`. A dropdown opened while
    /// monitoring is paused shows the last values and samples nothing.
    private var openDetails: Set<ObjectIdentifier> = []

    init(
        features: [any Feature], settings: SettingsStore, sampler: Sampler,
        historyRecorder: HistoryRecorder? = nil, activator: any DropdownActivating = AppDropdownActivator()
    ) {
        self.features = features
        self.historyRecorder = historyRecorder
        self.activator = activator
        self.settings = settings
        self.sampler = sampler
        self.pause = MonitoringPause(sampler: sampler)
        self.settingsHelper = NSHostingView(rootView: SettingsOpenerView(opener: settingsOpener))
        super.init()
        settingsHelper.frame = .zero
        pause.onPause = { [weak self] in self?.pauseRunningFeatures() }
        pause.onResume = { [weak self] in self?.resumeRunningFeatures() }
        historyRecorder?.isRecorded = { [weak self] in self?.keepsHistory(of: $0) ?? true }
        for feature in features {
            feature.observeMenuBarItems { [weak self] in
                guard let self else { return }
                self.reload()
                self.onItemsChange?()
            }
        }
    }

    /// Opens Settings in front of other apps, from AppKit code.
    func openSettings() {
        settingsOpener.request()
    }

    /// Re-reads settings: shows the instances of the modules that are on whose items are
    /// present, and the spacers, in the order saved in Settings (feature order until the user
    /// moves one), restyles them, and starts or stops each feature depending on whether its
    /// module is on with any instance or alert. A feature keeps running while its instances' items
    /// are away, so it notices them come back.
    ///
    /// macOS puts each new status item to the left of the existing ones, so when the shown
    /// items or their order change, every item is removed and created again right to left.
    /// An item turned on later then lands in its place instead of at the far left.
    func reload() {
        #if DEBUG
            defer { runHistoryHoverDemoIfAsked() }
        #endif
        let instances = MenuBarLayout.instances(features: features, settings: settings)
        runFeatures(for: instances)
        let wanted = instances.filter(\.isShown)
        forgetUnwatchedWarnings(shown: wanted)
        let wantedIDs = wanted.map(\.id)
        // Rebuilding closes every dropdown, so while one is open the new items wait for it
        // to close (`popoverDidClose`), and the shown ones are only restyled.
        let isDropdownOpen = isAnyDropdownOpen
        isRebuildPending = wantedIDs != displayedItemIDs && isDropdownOpen
        if wantedIDs == displayedItemIDs || isDropdownOpen {
            wanted.forEach(restyle)
            entries.values.forEach(refreshHistoryHover)
        } else {
            removeAllItems()
            for instance in wanted.reversed() { create(instance) }
            displayedItemIDs = wantedIDs
        }
        updateFallback()
        attachSettingsHelper()
        reportShownModules()
        Self.logger.info("Menu bar shows \(self.entries.count, privacy: .public) item(s)")
    }

    private static let logger = Log.logger(category: "app")

    // MARK: - Status items

    /// Refreshes a shown instance's label for its current options, or a spacer's width.
    private func restyle(_ instance: MenuBarInstance) {
        if let spacer = spacers[instance.id] {
            spacer.length = settings.spacerWidth(id: instance.id).points
        }
        if instance.isCombined { restyleCombined() }
        guard let entry = entries[instance.id], let item = instance.item else { return }
        let options = item.options(in: settings, instanceID: instance.id)
        entry.statusItem.button?.setAccessibilityLabel(Self.accessibilityLabel(instance, item: item, options: options))
        entry.hostingView.setLabel(label(for: item, options: options, in: entry.statusItem))
    }

    /// Adds a status item for `instance` to the left of the existing ones.
    private func create(_ instance: MenuBarInstance) {
        guard let item = instance.item, let feature = instance.feature else {
            if instance.isCombined { createCombined() } else { createSpacer(instance.id) }
            return
        }
        let options = item.options(in: settings, instanceID: instance.id)
        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let hostingView = StatusItemHostingView(
            rootView: label(for: item, options: options, in: statusItem))
        if let button = statusItem.button {
            button.setAccessibilityLabel(Self.accessibilityLabel(instance, item: item, options: options))
            button.target = self
            button.action = #selector(togglePopover(_:))
            hostingView.show(in: button)
        }
        let (popover, popoverContent) = makePopover(for: feature, itemID: item.id)
        entries[instance.id] = Entry(
            feature: feature, itemID: item.id, statusItem: statusItem, hostingView: hostingView,
            popover: popover, popoverContent: popoverContent)
        logCreation(instance.id)
    }

    /// Removes every feature status item and spacer.
    private func removeAllItems() {
        let removed = entries.values
        entries = [:]
        removed.forEach(remove)
        spacers.values.forEach(NSStatusBar.system.removeStatusItem)
        spacers = [:]
        removeCombined()
    }

    /// Tears down a status item that is no longer shown. The entry must already be out of
    /// `entries`; an open popover is closed here and its feature told directly, since the
    /// delegate callback can no longer find the entry. The feature is told even when the popover
    /// is already off screen: macOS may not have reported the close yet.
    private func remove(_ entry: Entry) {
        if entry.popover.isShown {
            entry.popover.delegate = nil
            entry.popover.close()
        }
        if openDetails.remove(ObjectIdentifier(entry.popover)) != nil {
            entry.feature.detailDidClose()
        }
        entry.hostingView.removeFromSuperview()
        NSStatusBar.system.removeStatusItem(entry.statusItem)
    }

    /// Shows the fallback item exactly when no feature item is shown.
    private func updateFallback() {
        let isEmpty = entries.isEmpty && combined == nil
        if isEmpty, fallback == nil {
            fallback = FallbackStatusItem { [weak self] in self?.openSettings() }
        } else if !isEmpty, let fallback {
            fallback.remove()
            self.fallback = nil
        }
    }

    /// Keeps the Settings helper view in a live status item button. At least one status
    /// item always exists (a feature item or the fallback).
    private func attachSettingsHelper() {
        let button = fallback?.button ?? entries.values.first?.statusItem.button ?? combined?.statusItem.button
        guard let button, settingsHelper.superview !== button else { return }
        settingsHelper.removeFromSuperview()
        button.addSubview(settingsHelper)
    }

    /// The item's label, resizing the status item to fit whenever its width changes.
    private func label(for item: MenuBarItem, options: MenuBarOptions, in statusItem: NSStatusItem)
        -> AnyView
    {
        // VoiceOver focuses the status button, not the hosted SwiftUI view (its hitTest
        // returns nil so clicks reach the button), so the button is the item's single
        // accessibility element: `show` sets its label to the item title, and here the
        // label mirrors every new reading into the button's accessibility value. The
        // hosted view is hidden from accessibility so the item isn't announced twice.
        AnyView(
            PauseEnvironment(pause: pause) {
                LiveMenuBarLabel(
                    item: item, options: options, followsStyleOverride: true,
                    onReadingChange: { [weak statusItem] reading in
                        statusItem?.button?.setAccessibilityValue(MenuBarLabel.accessibilityValueText(for: reading))
                    })
            }
            .environment(\.warningStates, warnings)
            .accessibilityHidden(true)
            .fixedSize()
            .padding(.horizontal, Self.labelPadding)
            .frame(maxHeight: .infinity)
            // Weak: the status item owns this view through its button, so a strong
            // capture would keep removed items (and their SwiftUI graphs) alive.
            .onGeometryChange(for: CGFloat.self, of: \.size.width) { [weak statusItem] width in
                statusItem?.length = width
            })
    }

    static let labelPadding: CGFloat = 1

    // MARK: - Popovers

    /// A transient popover sized to its SwiftUI content, so it is never taller than the
    /// dropdown; ``DropdownPopoverController`` animates size changes while it is shown.
    private func makePopover(for feature: any Feature, itemID: String)
        -> (NSPopover, DropdownPopoverController)
    {
        let popover = NSPopover()
        popover.behavior = .transient
        popover.delegate = self
        let content = PopoverContent(
            detail: feature.detailView(for: itemID), menuItems: feature.menuItems(for: itemID), visibleHeight: nil,
            historyHover: historyHoverAction(for: feature, itemID: itemID), pause: pause
        ) { [weak popover] in
            popover?.performClose(nil)
        }
        let controller = DropdownPopoverController(content: NSHostingController(rootView: content), popover: popover)
        return (popover, controller)
    }

    /// Ids of the items whose dropdown is open; at most one.
    var shownDropdownIDs: [String] {
        displayedItemIDs.filter { entries[$0]?.popover.isShown == true }
    }

    /// Opens or closes the dropdown of the instance with `itemID`, as a click on it does.
    func toggleDropdown(itemID: String) {
        // AppKit raises an exception for a popover at a view without a window.
        guard let button = entries[itemID]?.statusItem.button, button.window != nil else { return }
        togglePopover(button)
    }

    @objc func togglePopover(_ sender: NSStatusBarButton) {
        guard let entry = entries.values.first(where: { $0.statusItem.button === sender }) else {
            return
        }
        if entry.popover.isShown {
            entry.popover.performClose(sender)
        } else {
            // One dropdown at a time: a click on another Gauge item doesn't count as a click
            // outside a transient popover, so the open one is closed here.
            closeAllDropdowns(sender)
            // Cap the dropdown for the screen this status item is on, not the main screen.
            // Set synchronously on the root view so the popover opens at its final size.
            // History is checked again on every open: the store opens after launch.
            entry.popoverContent.setRootView(
                entry.popoverContent.content.rootView
                    .onScreen(ofVisibleHeight: sender.window?.screen?.visibleFrame.height)
                    .showingHistory(historyHoverAction(for: entry.feature, itemID: entry.itemID)))
            DropdownActivation.open(with: activator) {
                entry.popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
            } window: {
                entry.popover.contentViewController?.view.window
            }
        }
    }

    // MARK: - History

    #if DEBUG
        var didRunHistoryHoverDemo = false
    #endif

    private func feature(for popover: NSPopover) -> (any Feature)? {
        entries.values.first { $0.popover === popover }?.feature
    }

    func popoverDidShow(_ notification: Notification) {
        guard let popover = notification.object as? NSPopover, !pause.isPaused,
            let feature = feature(for: popover)
        else { return }
        openDetails.insert(ObjectIdentifier(popover))
        feature.detailDidOpen()
    }

    func popoverDidClose(_ notification: Notification) {
        guard let popover = notification.object as? NSPopover else { return }
        if openDetails.remove(ObjectIdentifier(popover)) != nil {
            feature(for: popover)?.detailDidClose()
        }
        dropdownDidClose()
    }

    /// After any dropdown closed: rebuilds the menu bar if it waited for that, and gives focus
    /// back unless another Gauge dropdown opened.
    func dropdownDidClose() {
        if isRebuildPending { reload() }
        // Wait a turn: a click on another Gauge item closes this dropdown first and opens
        // its own right after, and focus should stay with Gauge then.
        Task { @MainActor [weak self] in
            guard let self, !self.isAnyDropdownOpen else { return }
            self.activator.returnFocus()
        }
    }

    /// Whether a dropdown, a module's or the Combined one, is open.
    var isAnyDropdownOpen: Bool {
        entries.values.contains { $0.popover.isShown } || combined?.popover.isShown == true
    }

    /// Closes every open dropdown: one at a time, as a click on another Gauge item doesn't
    /// count as a click outside a transient popover.
    func closeAllDropdowns(_ sender: Any?) {
        for other in entries.values where other.popover.isShown {
            other.popover.performClose(sender)
        }
        if let combined, combined.popover.isShown { combined.popover.performClose(sender) }
    }
}

// MARK: - History

extension StatusBarController {
    /// Re-reads whether `entry`'s graph shows history, after history was turned on or off.
    private func refreshHistoryHover(_ entry: Entry) {
        entry.popoverContent.setRootView(
            entry.popoverContent.content.rootView.showingHistory(
                historyHoverAction(for: entry.feature, itemID: entry.itemID)))
    }
}
