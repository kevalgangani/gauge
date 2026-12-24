import GaugeCore
import GaugeUI
import Testing

@testable import Gauge

/// Pins what the Welcome window's choices make of the menu bar, in its strip and with Continue.
@MainActor
@Suite(.serialized)
final class WelcomeChoicesTests: WelcomeTestCase {
    // MARK: The strip

    private func strip(_ model: WelcomeModel) -> [String] { model.instances.filter(\.isShown).map(\.id) }

    @Test func theStripFollowsTheSwitchesInMenuBarOrder() throws {
        let model = makeModel()
        #expect(strip(model) == ["cpu", "memory", "temperature"])
        model.setOn(true, try row(model, "clock"))
        model.setOn(true, try row(model, "combined"))
        model.setOn(true, try row(model, "gpu"))
        model.setOn(false, try row(model, "memory"))
        #expect(strip(model) == ["cpu", "cpu.gpu", "temperature", "clock", "combined"])
        // Combined starts with the first modules that are on, whether they have an item or not.
        #expect(model.combinedEntries.map(\.item.id) == ["cpu", "memory", "temperature"])
    }

    /// Whatever is chosen, the strip is the menu bar that Continue makes: with copies, gaps, the
    /// user's order and Combined's place in it.
    @Test func theStripIsWhatContinueMakes() throws {
        settings.hasSeenWelcome = true
        settings.setInstanceIDs(["cpu", "cpu#2"], templateID: "cpu")
        settings.spacerIDs = ["spacer"]
        settings.isCombinedEnabled = true
        settings.menuBarOrder = ["combined", "temperature", "cpu#2", "spacer", "memory", "cpu"]
        settings.setEnabled(false, itemID: "network")
        let model = makeModel()
        controller?.reload()
        #expect(strip(model) == controller?.displayedItemIDs)
        for id: FeatureID in ["network", "clock", "sound"] { model.setOn(true, try row(model, id)) }
        model.setOn(false, try row(model, "memory"))
        let promised = strip(model)
        #expect(promised.contains("cpu#2") && promised.contains("spacer") && promised.contains("clock"))
        #expect(model.finish())
        #expect(controller?.displayedItemIDs == promised)
        #expect(settingsModel?.combined.labelEntries.map(\.id) == model.combinedEntries.map(\.id))
    }

    /// The strip shows live values, so what is chosen runs while the window is open, and only then,
    /// also when its module is off.
    @Test func whatIsChosenRunsWhileTheWindowIsOpen() throws {
        let disk = WelcomeFeature<DiskWelcomeID>(["disk": false])
        let clock = WelcomeFeature<ClockWelcomeID>(["clock": true])
        let model = makeModel(modules(with: disk).map { $0.featureID == "clock" ? clock : $0 })
        model.start()
        #expect(!disk.isRunning && !clock.isRunning)
        for id: FeatureID in ["disk", "clock"] { model.setOn(true, try row(model, id)) }
        #expect(disk.isRunning && clock.isRunning)
        model.stop()
        #expect(!disk.isRunning && !clock.isRunning)
    }

    /// Combined can show a module whose own card is off. Without readings its place in the strip is empty.
    @Test func whatCombinedShowsRunsToo() throws {
        let memory = WelcomeFeature<MemoryPageID>(["memory": true])
        let model = makeModel(modules(with: memory))
        model.start()
        model.setOn(false, try row(model, "memory"))
        #expect(!memory.isRunning)
        model.setOn(true, try row(model, "combined"))
        #expect(model.combinedEntries.map(\.item.id).contains("memory"))
        #expect(memory.isRunning)
        model.setOn(false, try row(model, "combined"))
        #expect(!memory.isRunning)
        model.stop()
    }

    // MARK: Nothing selected

    @Test func saysSoWhenEveryItemIsOff() {
        let model = makeModel()
        #expect(!model.showsNothing)
        for row in model.rows { model.setOn(false, row) }
        #expect(model.showsNothing)
    }

    // MARK: Continue

    @Test func continueSavesTheChoicesShowsThemAndSetsTheFlag() throws {
        let model = makeModel()
        model.setOn(false, try row(model, "memory"))
        model.setOn(true, try row(model, "disk"))

        #expect(model.finish())

        #expect(settings.hasSeenWelcome)
        #expect(settings.isEnabled(itemID: "memory", default: true) == false)
        #expect(settings.isEnabled(itemID: "disk", default: false))
        // Every card's item is written, so later changes to an item's default don't move it.
        for id in [
            "cpu", "cpu.gpu", "memory", "temperature", "network", "disk", "battery", "sound.volume", "keepAwake",
        ] {
            #expect(defaults.object(forKey: "item.\(id).enabled") != nil, "\(id)")
        }
        #expect(controller?.displayedItemIDs == ["cpu", "temperature", "disk"])
        // Off means no item. The modules stay on, for Combined, shortcuts and other dropdowns.
        for id: FeatureID in ["gpu", "network", "sound"] { #expect(settings.isModuleEnabled(id), "\(id)") }
    }

    /// Clock is off as a module until it is wanted, with its item ready (ruling 18).
    @Test func clockIsSwitchedAsAWhole() throws {
        let model = makeModel()
        #expect(model.finish())
        #expect(!settings.isModuleEnabled("clock"))
        #expect(controller?.displayedItemIDs.contains("clock") == false)

        let again = makeModel()
        again.setOn(true, try row(again, "clock"))
        #expect(again.finish())
        #expect(defaults.object(forKey: "module.clock.enabled") as? Bool == true)
        #expect(controller?.displayedItemIDs.contains("clock") == true)

        let third = makeModel()
        #expect(try third.isOn(row(third, "clock")))
        third.setOn(false, try row(third, "clock"))
        #expect(third.finish())
        #expect(!settings.isModuleEnabled("clock"))
        #expect(settings.isEnabled(itemID: "clock", default: true))
    }

    @Test func combinedIsTurnedOnWithItsFirstReadings() throws {
        let model = makeModel()
        model.setOn(true, try row(model, "combined"))
        #expect(model.finish())
        #expect(settings.isCombinedEnabled)
        #expect(settingsModel?.combined.labelEntries.isEmpty == false)
    }

    @Test func continueDoesNotSaveAnUnavailableModule() {
        let model = makeModel(modules(with: WelcomeFeature<SensorsWelcomeID>([:], isAvailable: false)))
        #expect(model.finish())
        #expect(defaults.object(forKey: "item.temperature.enabled") == nil)
    }

    @Test func continueRegistersTheLoginItem() {
        let model = makeModel()
        #expect(model.finish())
        #expect(loginItem.isEnabled)
        #expect(model.launchAtLoginError == nil)
    }

    @Test func continueLeavesTheLoginItemAloneWhenItAlreadyMatches() {
        let model = makeModel()
        model.launchAtLogin = false
        #expect(model.finish())
        #expect(loginItem.changes.isEmpty)
    }

    @Test func failedRegistrationTurnsTheToggleOffShowsTheErrorAndStaysOpen() {
        loginItem.error = FakeLoginItem.Failure()
        let model = makeModel()

        #expect(!model.finish())

        #expect(!model.launchAtLogin)
        #expect(model.launchAtLoginError == "Registration failed.")
        #expect(!settings.hasSeenWelcome)
        // With the toggle now off, Continue goes through.
        #expect(model.finish())
        #expect(settings.hasSeenWelcome)
    }

    @Test func changingTheToggleClearsTheError() {
        loginItem.error = FakeLoginItem.Failure()
        let model = makeModel()
        _ = model.finish()
        model.launchAtLogin = true
        #expect(model.launchAtLoginError == nil)
    }

    // MARK: Shown again

    @Test func shownAgainStartsFromTheCurrentSettings() {
        settings.hasSeenWelcome = true
        settings.setEnabled(false, itemID: "cpu")
        settings.setEnabled(true, itemID: "disk")
        settings.setModuleEnabled(false, "memory")
        // Not saved yet: the item's own default (on), not Welcome's.
        let model = makeModel()
        #expect(on(model) == ["disk", "sensors", "network", "battery"])
        #expect(!model.launchAtLogin)
    }

    /// Another of the module's items counts too, and stays the one that is shown.
    @Test func shownAgainASwitchNobodyTouchedChangesNothing() throws {
        settings.hasSeenWelcome = true
        settings.setEnabled(false, itemID: "temperature")
        settings.setEnabled(true, itemID: "fans")
        settings.setModuleEnabled(false, "memory")
        let model = makeModel()
        #expect(try model.isOn(row(model, "sensors")))
        #expect(model.finish())
        #expect(!settings.isEnabled(itemID: "temperature", default: true))
        #expect(settings.isEnabled(itemID: "fans", default: false))
        #expect(!settings.isModuleEnabled("memory"))
        // Not even the default of an item is written.
        for id in ["cpu", "memory", "network", "disk", "clock"] {
            #expect(defaults.object(forKey: "item.\(id).enabled") == nil, "\(id)")
        }
    }

    /// Off, Continue, and on again another day: the same items, not only the main one.
    @Test func turningACardOnAgainBringsBackWhatItHad() throws {
        settings.hasSeenWelcome = true
        settings.setEnabled(false, itemID: "temperature")
        settings.setEnabled(true, itemID: "fans")
        settings.setInstanceIDs(["fans", "fans#2"], templateID: "fans")
        for isOn in [false, true] {
            let model = makeModel()
            #expect(try model.isOn(row(model, "sensors")) == !isOn)
            model.setOn(isOn, try row(model, "sensors"))
            #expect(model.finish())
            #expect(settings.isEnabled(itemID: "fans", default: false) == isOn)
        }
        #expect(!settings.isEnabled(itemID: "temperature", default: true))
        #expect(controller?.displayedItemIDs.filter { $0.hasPrefix("fans") } == ["fans", "fans#2"])
        // Brought back, there is nothing to remember.
        #expect(settings.itemsHiddenByWelcome("sensors").isEmpty)
    }

    /// A device that is away can't come back with the others, but can the next time.
    @Test func whatIsAwayWhenItsCardComesOnStaysRemembered() throws {
        settings.hasSeenWelcome = true
        let bluetooth = WelcomeFeature<BluetoothWelcomeID>(["battery.device.a": false, "battery.device.b": false])
        for id in ["battery.device.a", "battery.device.b"] { settings.setEnabled(true, itemID: id) }
        func turn(_ isOn: Bool) throws -> [String] {
            let model = makeModel(modules(with: bluetooth))
            model.setOn(isOn, try row(model, "bluetooth"))
            #expect(model.finish())
            return bluetooth.menuBarItems.map(\.id).filter { settings.isEnabled(itemID: $0, default: false) }
        }
        #expect(try turn(false) == [])
        bluetooth.absent = ["battery.device.b"]
        #expect(try turn(true) == ["battery.device.a"])
        #expect(try turn(false) == [])
        bluetooth.absent = []
        #expect(try turn(true) == ["battery.device.a", "battery.device.b"])
    }

    /// Settings has the last word on a module's items: what Welcome hid before that is old.
    @Test(arguments: [true, false]) func aChangeInSettingsEndsWhatWelcomeRemembers(isModulesOwn: Bool) throws {
        settings.hasSeenWelcome = true
        settings.setEnabled(false, itemID: "temperature")
        settings.setEnabled(true, itemID: "fans")
        let sensors = WelcomeFeature<SensorsWelcomeID>(["temperature": true, "fans": false])
        let model = makeModel(modules(with: sensors))
        model.setOn(false, try row(model, "sensors"))
        #expect(model.finish())
        #expect(settings.itemsHiddenByWelcome("sensors") == ["fans"])
        // Another module's items don't matter.
        let settingsModel = try #require(settingsModel)
        settingsModel.setEnabled(true, try #require(settingsModel.entry(id: "disk")).item)
        #expect(settings.itemsHiddenByWelcome("sensors") == ["fans"])

        controller?.onItemsChange = { settingsModel.refreshEntries() }
        for isOn in [true, false] {
            if isModulesOwn {
                // As a device's switch on Bluetooth's page does.
                settings.setEnabled(isOn, itemID: "temperature")
                sensors.reportItems()
            } else {
                settingsModel.setEnabled(isOn, try #require(settingsModel.entry(id: "temperature")).item)
            }
        }
        #expect(settings.itemsHiddenByWelcome("sensors").isEmpty)
        let again = makeModel(modules(with: sensors))
        again.setOn(true, try row(again, "sensors"))
        #expect(again.finish())
        #expect(settings.isEnabled(itemID: "temperature", default: false))
        #expect(!settings.isEnabled(itemID: "fans", default: false))
    }

    /// The module comes back with the items it had.
    @Test func turningAModuleThatIsOffOnSwitchesItOn() throws {
        settings.hasSeenWelcome = true
        settings.setModuleEnabled(false, "memory")
        let model = makeModel()
        model.setOn(true, try row(model, "memory"))
        #expect(model.finish())
        #expect(settings.isModuleEnabled("memory"))
        #expect(controller?.displayedItemIDs.contains("memory") == true)
    }

    /// It may have been changed in System Settings since the window opened.
    @Test func shownAgainAnUntouchedLoginSwitchIsLeftAlone() {
        settings.hasSeenWelcome = true
        loginItem.isEnabled = true
        let model = makeModel()
        loginItem.isEnabled = false
        #expect(model.finish())
        #expect(loginItem.changes.isEmpty)
    }

    @Test func shownAgainTurnsTheLoginItemOffWhenAsked() {
        settings.hasSeenWelcome = true
        loginItem.isEnabled = true
        let model = makeModel()
        #expect(model.launchAtLogin)
        model.launchAtLogin = false
        #expect(model.finish())
        #expect(!loginItem.isEnabled)
    }
}
