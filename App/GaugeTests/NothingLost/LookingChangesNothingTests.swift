import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import Gauge
@testable import SoundFeature

/// Looking never changes anything: opening Settings, the preview of a dropdown or the dropdown itself
/// saves no setting, changes nothing on the Mac and leaves nothing running that didn't before.
///
/// It goes through every module of the app, with nothing saved and with every setting of 1.7.0. A new
/// module needs its stand-ins in `StandInModules`.
@MainActor
@Suite(.serialized)
struct LookingChangesNothingTests {
    /// What may be saved by looking: the names of the disks and devices seen, so that Settings can still
    /// name one that is gone. As in 1.7.0.
    private static let namesSeen: Set = ["disk.knownVolumes", "devices.known"]

    /// What there is before and after.
    private struct Moment {
        let saved: [String: String]
        /// Gauge's own settings: something could go past the ones it was given.
        let ownSettings: [String: String]
        let changes: [String]
        let running: Set<FeatureID>

        @MainActor init(_ modules: StandInModules) {
            saved = modules.saved.filter { !LookingChangesNothingTests.namesSeen.contains($0.key) }
            // macOS keeps the places of windows and menu bar items among them, and Sparkle its times.
            let own = Bundle.main.bundleIdentifier.flatMap(UserDefaults.standard.persistentDomain(forName:)) ?? [:]
            ownSettings =
                own.filter { !$0.key.hasPrefix("NS") && !$0.key.hasPrefix("SU") }.mapValues { "\($0)" }
            changes = modules.changes.all
            running = modules.controller.startedFeatures
        }

        /// What is different, in words.
        func differences(since before: Moment) -> [String] {
            func changed(_ now: [String: String], _ then: [String: String], _ place: String) -> [String] {
                Set(now.keys).union(then.keys).filter { now[$0] != then[$0] }.sorted()
                    .map { "\(place) \($0): \(then[$0] ?? "nothing") became \(now[$0] ?? "nothing")" }
            }
            return changes.dropFirst(before.changes.count)
                + changed(saved, before.saved, "saved")
                + changed(ownSettings, before.ownSettings, "saved for Gauge itself")
                + running.subtracting(before.running).map { "\($0.rawValue) goes on running" }.sorted()
        }
    }

    /// Every module of the app is looked at, so nobody forgets a new one.
    @Test func everyModuleHasItsStandIns() throws {
        let app = try #require(HostApp.delegate)
        #expect(
            Set(StandInModules().features.map(\.featureID)) == Set(app.settingsModel.features.map(\.featureID)))
    }

    /// Off, or on with nothing of it in the menu bar: either way the module isn't running.
    @Test(arguments: [false, true], [false, true])
    func lookingAtAModulesSettings(isOn: Bool, comesFrom170: Bool) async throws {
        let saved = comesFrom170 ? try SavedSettings.from170() : [:]
        for id in StandInModules().features.map(\.featureID) {
            let modules = StandInModules(saved: saved)
            hideEverything(in: modules, isOn: isOn)
            let module = try #require(modules.model.modules.first { $0.id == id })
            var differences: [String] = []
            for tab in modules.model.tabs(of: module) {
                differences += try await looking(
                    at: page(tab, of: module, in: modules), "its \(tab.rawValue) tab", modules)
            }
            differences += try await looking(at: preview(of: module, in: modules), "its preview", modules)
            // Sound acts while it is only previewed, until its redesign is merged. This fails then: take it out.
            withKnownIssue {
                #expect(differences.isEmpty, "\(id.rawValue), on: \(isOn), from 1.7.0: \(comesFrom170)")
            } when: {
                id == "sound" && isOn && comesFrom170
            }
        }
    }

    /// With the module running, as it is when there is something to click.
    @Test(arguments: [false, true])
    func openingAModulesDropdown(comesFrom170: Bool) async throws {
        let saved = comesFrom170 ? try SavedSettings.from170() : [:]
        for id in StandInModules().features.map(\.featureID) {
            let modules = StandInModules(saved: saved)
            hideEverything(in: modules, isOn: true)
            let feature = try #require(modules.features.first { $0.featureID == id })
            let hold = modules.controller.holdDropdown(of: feature)
            try await Task.sleep(for: .milliseconds(200))
            var differences: [String] = []
            feature.detailDidOpen()
            differences += try await looking(at: feature.detailView.frame(width: 320), "its dropdown", modules)
            feature.detailDidClose()
            feature.summaryDidOpen()
            differences += try await looking(at: feature.combinedSummary.frame(width: 292), "its block", modules)
            if let detail = feature.combinedDetail {
                feature.detailDidOpen()
                differences += try await looking(at: detail.frame(width: 292), "its open block", modules)
                feature.detailDidClose()
            }
            feature.summaryDidClose()
            #expect(differences.isEmpty, "\(id.rawValue), from 1.7.0: \(comesFrom170)")
            withExtendedLifetime(hold) {}
        }
    }

    /// The pages that belong to no module, in the real window, and the tabs of the App Switcher.
    @Test(arguments: [false, true])
    func lookingAtTheOtherPages(comesFrom170: Bool) async throws {
        let app = try #require(HostApp.delegate)
        let modules = StandInModules(saved: comesFrom170 ? try SavedSettings.from170() : [:])
        hideEverything(in: modules, isOn: true)
        var differences: [String] = []
        for page in [SettingsDestination.general, .combined, .appSwitcher, .about] {
            modules.model.destination = page
            let view = withEnvironment(
                SettingsView(model: modules.model, appSwitcher: modules.appSwitcher)
                    .environment(app.updatesModel).environment(app.welcome))
            differences += try await looking(at: view, "\(page)", modules)
        }
        for tab in modules.appSwitcher.tabs {
            differences += try await looking(
                at: Form { tab.content }.formStyle(.grouped).frame(width: 686, height: 588), "\(tab.id)", modules)
        }
        differences += try await looking(
            at: withEnvironment(ShortcutsSheet(model: modules.model)), "the shortcuts", modules)
        #expect(differences.isEmpty, "from 1.7.0: \(comesFrom170)")
    }

    /// Combined's page with Combined on, and all that opens from it.
    @Test(arguments: [false, true])
    func lookingAtCombinedsPage(comesFrom170: Bool) async throws {
        let modules = try await combined(comesFrom170: comesFrom170)
        let model = modules.model.combined
        #expect(!model.readings.isEmpty)
        modules.model.destination = .combined
        var differences = try await looking(
            at: withEnvironment(CombinedSettingsPane(model: modules.model)), "its page", modules)
        for reading in model.readings {
            differences += try await looking(
                at: CombinedReadingPopover(model: modules.model, readingID: reading.id), reading.entryID, modules)
        }
        differences += try await looking(at: CombinedAddReading(combined: model), "Add Reading", modules)
        #expect(differences.isEmpty)
    }

    /// Combined's real dropdown with every module: each block opened and closed, and from it into the
    /// module's own dropdown and back.
    @Test(arguments: [false, true])
    func openingCombinedsDropdownAndEveryBlock(comesFrom170: Bool) async throws {
        let modules = try await combined(comesFrom170: comesFrom170)
        let controller = modules.controller
        let before = Moment(modules)
        controller.toggleCombinedDropdown()
        #expect(await settles { controller.combined?.lifecycle.summarized.count == modules.features.count })
        let combined = try #require(controller.combined)
        for feature in modules.features {
            let block = CombinedBlock.id(of: feature.featureID)
            combined.openBlock.toggle(block)
            #expect(await settles { combined.lifecycle.detailed === feature }, "\(feature.featureID.rawValue)")
            controller.showModuleInCombined(feature)
            #expect(combined.lifecycle.focused === feature)
            let back = { AccessibilityElement(of: combined.popoverContent.content.view).all }
            let name = "Back to Combined"
            #expect(await settles { back().contains { $0.label == name && $0.canBePressed } })
            try #require(back().first { $0.label == name && $0.canBePressed }).press()
            #expect(await settles { combined.lifecycle.focused == nil && combined.lifecycle.detailed === feature })
            combined.openBlock.toggle(block)
            #expect(await settles { combined.lifecycle.detailed == nil })
        }
        controller.closeAllDropdowns(nil)
        #expect(await settles { !controller.isCombinedDropdownShown && combined.lifecycle.summarized.isEmpty })
        #expect(await settles { controller.startedFeatures == before.running })
        #expect(Moment(modules).differences(since: before).isEmpty)
    }

    /// Combined alone in the menu bar, with every module on and in its dropdown.
    private func combined(comesFrom170: Bool) async throws -> StandInModules {
        let modules = StandInModules(saved: comesFrom170 ? try SavedSettings.from170() : [:])
        hideEverything(in: modules, isOn: true)
        modules.settings.combinedDropdownModules = modules.features.map(\.featureID)
        modules.model.combined.setEnabled(true)
        modules.controller.reload()
        await modules.controller.waitForItems()
        // As at launch: the volumes saved for apps hold from then on.
        for case let sound as SoundMonitor in modules.features { sound.appAudio.startIfNeeded() }
        // What a module does when it starts to run is no part of looking.
        try await Task.sleep(for: .milliseconds(300))
        return modules
    }

    // MARK: Steps

    /// Switches all modules, and takes everything out of the menu bar that would keep one running.
    private func hideEverything(in modules: StandInModules, isOn: Bool) {
        modules.settings.isCombinedEnabled = false
        for feature in modules.features {
            modules.settings.setModuleEnabled(isOn, feature.featureID)
            for item in feature.menuBarItems {
                modules.settings.setInstanceIDs([], templateID: item.id)
                modules.settings.setAlertEnabled(false, itemID: item.warningSettingsID)
            }
        }
        modules.model.apply(updatesMenuBar: false)
        modules.controller.updateRunningFeatures()
        #expect(modules.controller.startedFeatures.isEmpty)
    }

    private func page(
        _ tab: SettingsTab, of module: SettingsModel.Module, in modules: StandInModules
    ) -> some View {
        modules.model.destination = .module(module.id, tab)
        return withEnvironment(ModuleSettingsPane(model: modules.model, module: module))
            .frame(width: 686, height: 588)
    }

    private func withEnvironment(_ view: some View) -> some View {
        view.environment(DropdownHotkeys(featureIDs: ["cpu"], store: MemoryHotkeyStore(), setActions: { _ in }))
            .environment(AlertPermission(provider: FakeAlertNotifier()))
    }

    /// The preview as it is with the Settings window in sight, which a test's window may not be.
    private func preview(of module: SettingsModel.Module, in modules: StandInModules) -> some View {
        DropdownPreview(model: modules.model, module: module, canBeSeen: \.isVisible)
    }

    /// Shows `view` in a window for a moment, closes it, and says what is different then.
    private func looking(at view: some View, _ name: String, _ modules: StandInModules) async throws -> [String] {
        let before = Moment(modules)
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 900, height: 640), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        window.contentView = NSHostingView(rootView: view)
        window.orderBack(nil)
        try await Task.sleep(for: .milliseconds(200))
        window.contentView = nil
        window.close()
        _ = await settles { modules.controller.startedFeatures == before.running }
        // What was still on its way.
        try await Task.sleep(for: .milliseconds(200))
        return Moment(modules).differences(since: before).map { "\(name): \($0)" }
    }
}
