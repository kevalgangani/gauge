import AppKit
import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import HistoryKit
import SwiftUI
import Testing

@testable import Gauge

/// Pins which modules run for an alert, that those aren't recorded in history, and what
/// clicking an alert opens.
@MainActor
@Suite(.showsNothing, .serialized)
final class AlertRunningTests {
    private let defaults = TestDefaults().defaults
    private let settings: SettingsStore
    private let feature = LevelFeature(value: 0.5)

    init() {
        settings = SettingsStore(defaults: defaults)
    }
    private let target = AlertTarget(featureID: LevelFeature.id, itemID: LevelFeature.itemID)

    private func makeController(_ features: [any Feature]? = nil, recorder: HistoryRecorder? = nil)
        -> StatusBarController
    {
        StatusBarController(
            features: features ?? [feature], settings: settings, sampler: Sampler(interval: .seconds(60)),
            historyRecorder: recorder, activator: QuietActivator())
    }

    private func makeModel(_ controller: StatusBarController) -> SettingsModel {
        SettingsModel(
            features: controller.features, settings: settings, sampler: controller.sampler, controller: controller,
            historyRecorder: HistoryRecorder(sources: [], isEnabled: false) { nil })
    }

    // MARK: - Running

    @Test func aModuleRunsForItsAlertAlone() throws {
        settings.setEnabled(false, itemID: LevelFeature.itemID)
        let controller = makeController()
        controller.reload()
        #expect(feature.startCount == 0)

        let model = makeModel(controller)
        let item = try #require(feature.menuBarItems.first)
        #expect(!model.isAlertOn(item))
        model.setAlertEnabled(true, item)
        #expect(model.isAlertOn(item))
        #expect(feature.startCount == 1 && feature.stopCount == 0)
        #expect(controller.displayedItemIDs.isEmpty)

        model.setModuleEnabled(false, LevelFeature.id)
        #expect(feature.stopCount == 1)
        #expect(controller.runningFeaturesWithAlerts.isEmpty)
        model.setModuleEnabled(true, LevelFeature.id)
        #expect(feature.startCount == 2)
        model.setAlertEnabled(false, item)
        #expect(feature.stopCount == 2)
    }

    @Test func anAlertTurnedOnWhilePausedWaitsForResume() {
        settings.setEnabled(false, itemID: LevelFeature.itemID)
        let controller = makeController()
        controller.reload()
        controller.pause.toggle()
        settings.setAlertEnabled(true, itemID: LevelFeature.itemID)
        controller.reload()
        #expect(feature.startCount == 0 && controller.runningFeaturesWithAlerts.isEmpty)
        controller.pause.toggle()
        #expect(feature.startCount == 1 && controller.runningFeaturesWithAlerts.count == 1)
        controller.pause.toggle()
    }

    /// History keeps readings for the items shown in the menu bar, the Combined item's included.
    @Test func historyLeavesOutAModuleThatRunsOnlyForAnAlert() {
        let recorder = HistoryRecorder(sources: [feature], isEnabled: false) { nil }
        settings.setAlertEnabled(true, itemID: LevelFeature.itemID)
        let controller = makeController(recorder: recorder)
        controller.reload()
        #expect(recorder.isRecorded(feature))

        settings.setEnabled(false, itemID: LevelFeature.itemID)
        controller.reload()
        #expect(feature.stopCount == 0)
        #expect(!recorder.isRecorded(feature))

        settings.isCombinedEnabled = true
        settings.combinedEntries = [CombinedEntry(templateID: LevelFeature.itemID, style: .value)]
        controller.reload()
        #expect(recorder.isRecorded(feature))
    }

    /// The memory of a warning outlives a hidden item while its alert is on.
    @Test func anItemWithAnAlertIsNotForgottenWhenHidden() throws {
        let controller = makeController()
        let item = try #require(feature.menuBarItems.first)
        settings.setAlertEnabled(true, itemID: item.id)
        feature.level.value = 0.95
        controller.reload()
        controller.warnings.record(item.reading(), of: item, limit: 0.9)
        settings.setEnabled(false, itemID: item.id)
        controller.reload()
        #expect(controller.warnings.isPast(0.9, itemID: item.id))
        settings.setAlertEnabled(false, itemID: item.id)
        controller.reload()
        #expect(!controller.warnings.isPast(0.9, itemID: item.id))
    }

    // MARK: - Clicking an alert

    @Test func opensTheItemsOwnDropdown() async {
        feature.itemIDs = ["first", LevelFeature.itemID]
        let controller = makeController()
        let model = makeModel(controller)
        controller.reload()
        await controller.waitForItems()
        model.open(target)
        #expect(await waitUntil { controller.shownDropdownIDs == [LevelFeature.itemID] })
        // Clicking another alert about it leaves it open.
        model.open(target)
        #expect(controller.shownDropdownIDs == [LevelFeature.itemID])
        #expect(model.destination == .general)
        controller.closeAllDropdowns(nil)
        #expect(await waitUntil { controller.shownDropdownIDs.isEmpty })
    }

    @Test func opensTheModulesDropdownWhenTheItemIsNotShown() async {
        feature.itemIDs = ["first", LevelFeature.itemID]
        settings.setEnabled(false, itemID: LevelFeature.itemID)
        let controller = makeController()
        controller.reload()
        await controller.waitForItems()
        #expect(controller.openDropdown(for: target))
        #expect(await waitUntil { controller.shownDropdownIDs == ["first"] })
        controller.closeAllDropdowns(nil)
        #expect(await waitUntil { controller.shownDropdownIDs.isEmpty })
    }

    @Test func opensTheCombinedDropdownWhenOnlyThatShowsTheModule() async {
        settings.setEnabled(false, itemID: LevelFeature.itemID)
        settings.isCombinedEnabled = true
        settings.combinedEntries = [CombinedEntry(templateID: LevelFeature.itemID, style: .value)]
        let controller = makeController()
        controller.reload()
        await controller.waitForItems()
        #expect(controller.openDropdown(for: target))
        #expect(await waitUntil { controller.isCombinedDropdownShown })
        #expect(controller.openDropdown(for: target))
        #expect(controller.isCombinedDropdownShown)
        controller.closeAllDropdowns(nil)
        #expect(await waitUntil { !controller.isCombinedDropdownShown })
        #expect(!controller.openDropdown(for: AlertTarget(featureID: "gone", itemID: "gone")))
    }

    /// A clicked alert can start Gauge. Its item has no place in the menu bar then, and a dropdown
    /// shown at it would not appear.
    @Test func opensAsSoonAsItsItemHasAPlace() async {
        let controller = makeController()
        controller.placePatience = .seconds(60)
        controller.reload()
        #expect(!controller.areItemsPlaced)
        #expect(controller.openDropdown(for: target))
        #expect(await waitUntil { controller.shownDropdownIDs == [LevelFeature.itemID] })
        #expect(controller.waitingDropdown == nil)
        controller.closeAllDropdowns(nil)
        #expect(await waitUntil { controller.shownDropdownIDs.isEmpty })
    }

    /// One that opens by itself long after the click would only be in the way.
    @Test func itDoesNotWaitForAPlaceForever() async {
        let controller = makeController()
        controller.placePatience = .zero
        controller.reload()
        #expect(controller.openDropdown(for: target))
        #expect(controller.waitingDropdown != nil)
        #expect(await waitUntil { controller.waitingDropdown == nil })
        await controller.waitForItems()
        #expect(!controller.isAnyDropdownOpen)
    }

    /// AppKit raises an exception for a popover at a view without a window, so nothing is opened there,
    /// and the alert leads to Settings.
    @Test func withoutAWindowForItsItemItOpensNothing() async {
        let controller = makeController()
        controller.reload()
        await controller.waitForItems()
        controller.entries[LevelFeature.itemID]?.statusItem.button?.removeFromSuperview()
        #expect(!controller.openDropdown(for: target))
        #expect(controller.waitingDropdown == nil)
        #expect(controller.shownDropdownIDs.isEmpty)
    }

    /// What the user does next counts, not what was asked for before the item had its place.
    @Test func whatWaitsForAPlaceIsForgottenWhenItsItemGoes() async {
        let controller = makeController()
        controller.reload()
        #expect(controller.openDropdown(for: target))
        controller.hideItem(LevelFeature.itemID)
        #expect(controller.waitingDropdown == nil)
        await controller.waitForItems()
        #expect(controller.shownDropdownIDs.isEmpty)
    }

    /// Without an item in the menu bar it asks Settings for the module's Alerts. The menu bar isn't
    /// loaded here, so the test host opens no window.
    @Test func opensTheModulesPageWhenTheMenuBarDoesNotShowIt() {
        settings.setEnabled(false, itemID: LevelFeature.itemID)
        let model = makeModel(makeController())
        model.open(target)
        #expect(model.destination == .module(LevelFeature.id, .alerts))
    }

    /// Settings goes to the requested page, whether it was open already or opens for it. The view
    /// is in no window, so nothing comes to the front.
    @Test(arguments: [true, false])
    func settingsShowsTheRequestedPage(wasOpen: Bool) async {
        let controller = makeController()
        let model = makeModel(controller)
        let alerts = SettingsDestination.module(LevelFeature.id, .alerts)
        if !wasOpen { model.destination = alerts }
        let hotkeys = DropdownHotkeys(featureIDs: [LevelFeature.id], store: MemoryHotkeyStore(), setActions: { _ in })
        let updates = UpdatesModel(updater: FakeUpdater(), isConfigured: false, appVersion: "1")
        let welcome = WelcomeWindowController {
            WelcomeModel(settingsModel: model, settings: self.settings, loginItem: SystemLoginItem())
        }
        let view = NSHostingView(
            rootView: SettingsView(model: model, appSwitcher: IdleTool())
                .environment(hotkeys).environment(updates).environment(welcome)
                .environment(AlertPermission(provider: FakeAlertNotifier())))
        view.frame = NSRect(x: 0, y: 0, width: 900, height: 588)
        view.layoutSubtreeIfNeeded()
        let showsAlerts = {
            view.layoutSubtreeIfNeeded()
            return AccessibilityElement(of: view).all.contains { $0.text == "Turn red above a limit" }
        }
        if wasOpen {
            #expect(!showsAlerts())
            model.destination = alerts
        }
        #expect(await waitUntil { showsAlerts() })
        #expect(model.openTab(of: model.modules[0]) == .alerts)
    }
}

/// A tool that is off and does nothing.
@MainActor
private final class IdleTool: SettingsTool {
    var isEnabled = false
    var tabs: [SettingsToolTab] { [] }
    func apply() {}
}
