import GaugeCore
import GaugeTestSupport
import GaugeUI
import Testing

@testable import Gauge

/// The Welcome window with the app's real modules, for the three who see it: somebody new, somebody
/// who comes from 1.7.0, and somebody who opens it again.
@MainActor
@Suite(.serialized)
struct WelcomeOnRealModulesTests {
    private let loginItem = FakeLoginItem()

    private func welcome(_ modules: StandInModules) -> WelcomeModel {
        WelcomeModel(settingsModel: modules.model, settings: modules.settings, loginItem: loginItem)
    }

    /// Switches the cards `ids` in a showing of Welcome and presses Continue.
    private func choose(_ isOn: Bool, _ ids: [FeatureID], _ modules: StandInModules) throws {
        let model = welcome(modules)
        model.start()
        for id in ids { model.setOn(isOn, try #require(model.rows.first { $0.id == id })) }
        #expect(model.finish())
        model.stop()
    }

    /// What is saved, without the names of disks and devices that are kept by looking.
    private func saved(_ modules: StandInModules) -> [String: String] {
        modules.saved.filter { !["disk.knownVolumes", "devices.known"].contains($0.key) }
    }

    // MARK: Somebody new

    @Test func somebodyNewGetsTheMenuBarOf170() throws {
        let modules = StandInModules(isWaitingForWelcome: true)
        modules.controller.reload()
        #expect(modules.controller.displayedItemIDs.isEmpty)
        try choose(true, [], modules)
        #expect(modules.controller.displayedItemIDs == ["cpu", "memory", "temperature"])
        #expect(loginItem.isEnabled)
        // 1.7.0 shows these by itself, so going back there needs the "off" as well.
        for id in ["network", "battery"] { #expect(modules.saved["item.\(id).enabled"] == "0", "\(id)") }
        #expect(modules.changes.all.isEmpty)
    }

    // MARK: Somebody from 1.7.0

    /// Whoever finished Welcome in 1.7.0 doesn't get it again.
    @Test func whoComesFrom170IsNotWelcomedAgain() throws {
        #expect(StandInModules(saved: try SavedSettings.from170()).settings.hasSeenWelcome)
    }

    /// Gauge was quit with Welcome still open, but Settings had been used: what was chosen there stays,
    /// also of a module that is off.
    @Test func whoLeftWelcomeOpenIn170KeepsWhatWasChosen() throws {
        var values = try SavedSettings.from170()
        values["hasSeenWelcome"] = nil
        let modules = StandInModules(saved: values, isWaitingForWelcome: true)
        let before = saved(modules).filter { $0.key.hasPrefix("item.") || $0.key.hasPrefix("module.") }
        try choose(true, [], modules)
        let after = saved(modules)
        for (key, value) in before { #expect(after[key] == value, "\(key)") }
    }

    // MARK: Somebody who opens it again

    @Test(arguments: [false, true])
    func continueWithoutATouchChangesNothing(comesFrom170: Bool) throws {
        let modules = StandInModules(saved: try seen(comesFrom170))
        modules.controller.reload()
        let (before, shown) = (saved(modules), modules.controller.displayedItemIDs)
        try choose(true, [], modules)
        #expect(saved(modules) == before)
        #expect(modules.controller.displayedItemIDs == shown)
        #expect(loginItem.changes.isEmpty)
    }

    /// Each card in turn: off, Continue, on again, Continue. The disk of 1.7.0's settings isn't connected:
    /// `WelcomeChoicesTests` has that case.
    @Test(arguments: [false, true])
    func aCardThatGoesOffAndOnBringsBackTheSameMenuBar(comesFrom170: Bool) throws {
        let values = try seen(comesFrom170)
        let probe = welcome(StandInModules(saved: values))
        for id in probe.rows.filter(probe.isOn).map(\.id) where !(comesFrom170 && id == "disk") {
            let modules = StandInModules(saved: values)
            modules.controller.reload()
            let shown = modules.controller.displayedItemIDs
            let before = saved(modules)
            try choose(false, [id], modules)
            #expect(modules.controller.displayedItemIDs != shown, "\(id.rawValue)")
            try choose(true, [id], modules)
            #expect(modules.controller.displayedItemIDs == shown, "\(id.rawValue)")
            let after = saved(modules)
            for (key, value) in before { #expect(after[key] == value, "\(id.rawValue): \(key)") }
        }
    }

    /// Trying the cards runs their modules for the strip. Until Continue nothing is saved or changed.
    @Test(arguments: [false, true])
    func tryingEveryCardSavesAndChangesNothing(comesFrom170: Bool) async throws {
        let modules = StandInModules(saved: try seen(comesFrom170))
        modules.controller.reload()
        let (before, running) = (saved(modules), modules.controller.startedFeatures)
        let model = welcome(modules)
        model.start()
        for row in model.rows { model.setOn(true, row) }
        try await Task.sleep(for: .milliseconds(200))
        model.stop()
        #expect(modules.controller.startedFeatures == running)
        let after = saved(modules)
        let differences = Set(before.keys).union(after.keys).filter { before[$0] != after[$0] }.sorted()
        // Sound's fault again; see `LookingChangesNothingTests`.
        withKnownIssue {
            #expect(differences.isEmpty)
            #expect(modules.changes.all.isEmpty)
        } when: {
            comesFrom170
        }
    }

    private func seen(_ comesFrom170: Bool) throws -> [String: Any] {
        comesFrom170 ? try SavedSettings.from170() : ["hasSeenWelcome": true]
    }
}
