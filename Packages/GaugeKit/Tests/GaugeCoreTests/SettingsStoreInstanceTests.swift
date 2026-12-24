import Foundation
import GaugeTestSupport
import Testing

@testable import GaugeCore

/// Pins how menu bar item instances, modules, spacers and per-instance looks are saved, and
/// that settings saved before instances existed read back unchanged.
@Suite @MainActor struct SettingsStoreInstanceTests {
    @Test func aTemplateNeverSetHasOneInstanceWhenOnByDefault() throws {
        let (d, _) = try testDefaults()
        let s = SettingsStore(defaults: d)
        #expect(s.isEnabled(itemID: "cpu", default: true) && s.savedInstanceIDs(templateID: "cpu") == ["cpu"])
        #expect(!s.isEnabled(itemID: "disk", default: false))
    }

    /// Settings saved by earlier versions: CPU on as a graph, order CPU then Memory.
    @Test func earlierSettingsLoadAsTheSameSingleInstances() throws {
        let (d, _) = try testDefaults()
        d.set(true, forKey: "item.cpu.enabled")
        d.set("graph", forKey: "item.cpu.style")
        d.set(true, forKey: "item.cpu.showValue")
        d.set(false, forKey: "item.memory.enabled")
        d.set(["cpu", "memory"], forKey: "menuBar.order")
        let s = SettingsStore(defaults: d)
        #expect(s.isEnabled(itemID: "cpu", default: false) && s.savedInstanceIDs(templateID: "cpu") == ["cpu"])
        #expect(!s.isEnabled(itemID: "memory", default: true))
        #expect(s.style(itemID: "cpu", default: .value) == .graph)
        #expect(s.showValue(itemID: "cpu"))
        #expect(s.menuBarOrder == ["cpu", "memory"])
        #expect(s.appearance(itemID: "cpu") == .standard)
        #expect(s.isModuleEnabled("cpu"))
    }

    @Test func instancesRoundTripAndKeepTheEnabledKeyInStep() throws {
        let (d, _) = try testDefaults()
        let s = SettingsStore(defaults: d)
        s.setInstanceIDs(["cpu", "cpu#2"], templateID: "cpu")
        #expect(
            s.isEnabled(itemID: "cpu", default: false) && s.savedInstanceIDs(templateID: "cpu") == ["cpu", "cpu#2"])
        #expect(s.isEnabled(itemID: "cpu", default: false))
        s.setInstanceIDs([], templateID: "cpu")
        #expect(!s.isEnabled(itemID: "cpu", default: true))
        #expect(!s.isEnabled(itemID: "cpu", default: true))
        // Turned on again elsewhere (Welcome), it comes back as one instance.
        s.setEnabled(true, itemID: "cpu")
        #expect(s.isEnabled(itemID: "cpu", default: false) && s.savedInstanceIDs(templateID: "cpu") == ["cpu"])
    }

    /// Turning a template off keeps its instances, so turning it on again restores them.
    @Test func turningATemplateOffAndOnRestoresItsInstances() throws {
        let (d, _) = try testDefaults()
        let s = SettingsStore(defaults: d)
        s.setInstanceIDs(["cpu#2", "cpu"], templateID: "cpu")
        s.setEnabled(false, itemID: "cpu")
        #expect(!s.isEnabled(itemID: "cpu", default: true))
        s.setEnabled(true, itemID: "cpu")
        #expect(
            s.isEnabled(itemID: "cpu", default: false) && s.savedInstanceIDs(templateID: "cpu") == ["cpu#2", "cpu"])
    }

    @Test func storedInstancesOfOtherTemplatesAndRepeatsAreIgnored() throws {
        let (d, _) = try testDefaults()
        d.set(["memory", "cpu#2", "cpu#2", "cpux"], forKey: "item.cpu.instances")
        d.set(true, forKey: "item.cpu.enabled")
        let s = SettingsStore(defaults: d)
        #expect(s.isEnabled(itemID: "cpu", default: false) && s.savedInstanceIDs(templateID: "cpu") == ["cpu#2"])
        d.set(["memory"], forKey: "item.cpu.instances")
        #expect(s.isEnabled(itemID: "cpu", default: false) && s.savedInstanceIDs(templateID: "cpu") == ["cpu"])
    }

    @Test func modulesAreOnUntilTurnedOff() throws {
        let (d, _) = try testDefaults()
        let s = SettingsStore(defaults: d)
        #expect(s.isModuleEnabled("sensors"))
        s.setModuleEnabled(false, "sensors")
        #expect(!s.isModuleEnabled("sensors"))
        #expect(s.isModuleEnabled("cpu"))
    }

    @Test func spacersRoundTripWithTheirWidths() throws {
        let (d, _) = try testDefaults()
        let s = SettingsStore(defaults: d)
        #expect(s.spacerIDs.isEmpty)
        s.spacerIDs = ["spacer", "spacer#2"]
        #expect(s.spacerIDs == ["spacer", "spacer#2"])
        #expect(s.spacerWidth(id: "spacer") == .regular)
        s.setSpacerWidth(.wide, id: "spacer")
        #expect(s.spacerWidth(id: "spacer") == .wide)
        d.set(["spacer", "cpu"], forKey: "menuBar.spacers")
        #expect(s.spacerIDs == ["spacer"])
    }

    @Test func appearanceRoundTripsAndResets() throws {
        let (d, _) = try testDefaults()
        let s = SettingsStore(defaults: d)
        let custom = MenuBarAppearance(
            color: RGBAColor(red: 0, green: 0, blue: 1, alpha: 1), graphWidth: .wide, textSize: .small,
            textWeight: .semibold)
        s.setAppearance(custom, itemID: "cpu#2")
        #expect(s.appearance(itemID: "cpu#2") == custom)
        #expect(s.appearance(itemID: "cpu") == .standard)
        s.setAppearance(.standard, itemID: "cpu#2")
        #expect(s.appearance(itemID: "cpu#2") == .standard)
        d.set("huge", forKey: "item.cpu.graphWidth")
        d.set("#nope", forKey: "item.cpu.color")
        #expect(s.appearance(itemID: "cpu") == .standard)
    }

    /// A removed instance's own settings go, so one added later with the same id starts fresh.
    @Test func removingAnInstancesSettingsClearsThemButNotTheSharedWarning() throws {
        let (d, _) = try testDefaults()
        let s = SettingsStore(defaults: d)
        s.setStyle(.ring, itemID: "cpu#2")
        s.setShowValue(true, itemID: "cpu#2")
        s.setAppearance(MenuBarAppearance(graphWidth: .narrow), itemID: "cpu#2")
        s.setSpacerWidth(.wide, id: "spacer#2")
        s.setWarningEnabled(true, itemID: "cpu")
        s.removeInstanceSettings(itemID: "cpu#2")
        s.removeInstanceSettings(itemID: "spacer#2")
        #expect(s.style(itemID: "cpu#2", default: .value) == .value)
        #expect(!s.showValue(itemID: "cpu#2"))
        #expect(s.appearance(itemID: "cpu#2") == .standard)
        #expect(s.spacerWidth(id: "spacer#2") == .regular)
        #expect(s.warningEnabled(itemID: "cpu", default: false))
    }
}
