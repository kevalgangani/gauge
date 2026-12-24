import Foundation
import GaugeTestSupport
import Testing

@testable import GaugeCore

/// Starts from everything 1.7.0 could have saved and checks that moving to the new modules loses
/// none of it and keeps each choice's effect.
@Suite @MainActor struct SettingsMigrationTests {
    /// The CPU dropdown's sections as 1.7.0 had them.
    private let cpuSections = ["graph", "gpu", "loadAverage", "cores", "processes", "apps"]
        .map { DropdownSectionDefault(id: $0) }

    @Test func everyOldSettingKeepsItsValue() throws {
        try withFixture { store, defaults in
            let before = domain(store)
            SettingsMigration.run(defaults)
            let after = domain(store)
            for (key, value) in before where key != "dropdown.cpu.hidden" {
                #expect(isSame(after[key], value), "\(key) changed")
            }
            #expect(
                Set(after.keys).subtracting(before.keys) == [
                    "module.gpu.enabled", "module.bluetooth.enabled", "dropdown.gpu.color.gpu", "settings.version",
                ])
        }
    }

    @Test func gpuAndBluetoothTakeTheirOldModulesState() throws {
        try withFixture { _, defaults in
            SettingsMigration.run(defaults)
            let settings = SettingsStore(defaults: defaults)
            #expect(!settings.isModuleEnabled("gpu"))
            #expect(!settings.isModuleEnabled("bluetooth"))
        }
    }

    @Test func gpuKeepsItsGraphColour() throws {
        try withFixture { _, defaults in
            SettingsMigration.run(defaults)
            let settings = SettingsStore(defaults: defaults)
            #expect(settings.dropdownColor(featureID: "gpu", wellID: "gpu")?.hex == "#AA00FFFF")
        }
    }

    @Test func hiddenCoresBecomeAHiddenSection() throws {
        try withFixture { _, defaults in
            SettingsMigration.run(defaults)
            #expect(defaults.stringArray(forKey: "dropdown.cpu.hidden") == ["loadAverage", "cores"])
            #expect(shownCPUSections(defaults) == ["processes", "graph", "gpu", "apps"])
        }
    }

    @Test func coresAreHiddenWithoutASavedLayout() {
        withStore(["cpu.showCores": false]) { _, defaults in
            SettingsMigration.run(defaults)
            #expect(shownCPUSections(defaults) == ["graph", "gpu", "loadAverage", "processes", "apps"])
        }
    }

    @Test func coresHiddenTwiceAreListedOnce() {
        let layout: [String: Any] = [
            "cpu.showCores": false, "dropdown.cpu.hidden": ["cores"], "dropdown.cpu.sections": ["cores", "graph"],
        ]
        withStore(layout) { _, defaults in
            SettingsMigration.run(defaults)
            #expect(defaults.stringArray(forKey: "dropdown.cpu.hidden") == ["cores"])
        }
    }

    @Test func shownCoresAreLeftAlone() {
        withStore(["cpu.showCores": true]) { store, defaults in
            SettingsMigration.run(defaults)
            #expect(Set(domain(store).keys) == ["cpu.showCores", "settings.version"])
        }
    }

    @Test func combinedKeepsTheDropdownItShowed() throws {
        try withFixture { _, defaults in
            defaults.removeObject(forKey: "combined.dropdown")
            SettingsMigration.run(defaults)
            #expect(SettingsStore(defaults: defaults).combinedDropdownModules == ["cpu", "sensors", "battery"])
        }
    }

    @Test func combinedOwnersFollowTheReadings() {
        let entries = [
            "fans:value", "memory.pages:graph", "nonsense", "disk.volume.1A2B:bar", "cpu.gpu:ring", "network:graph",
            "sound.mic:value", "keepAwake:value", "temperature:value",
        ]
        let saved: [String: Any] = [
            "combined.enabled": true, "combined.entries": entries, "item.disk.volume.1A2B.enabled": true,
        ]
        withStore(saved) { _, defaults in
            SettingsMigration.run(defaults)
            #expect(
                defaults.stringArray(forKey: "combined.dropdown")
                    == ["sensors", "memory", "disk", "cpu", "network", "sound", "keepAwake"])
        }
    }

    /// 1.7.0 kept a removed volume or device in Combined's readings, but showed no block for it.
    @Test func readingsOfRemovedVolumesAndDevicesDoNotCount() {
        let saved: [String: Any] = [
            "combined.enabled": true,
            "combined.entries": [
                "disk.volume.GONE:bar", "battery.device.gone:value", "cpu.gpu:ring", "battery.device.kept:value",
            ],
            "item.disk.volume.GONE.enabled": false, "item.battery.device.kept.enabled": true,
        ]
        withStore(saved) { _, defaults in
            SettingsMigration.run(defaults)
            #expect(defaults.stringArray(forKey: "combined.dropdown") == ["cpu", "battery"])
        }
    }

    /// Every volume seen is an item now, so a reading left from one the user had removed would
    /// come back. 1.7.0 showed nothing for it, with Combined on or off.
    @Test(arguments: [true, false])
    func readingsOfRemovedVolumesAreTakenOut(isEnabled: Bool) {
        let entries = [
            "cpu:graph", "disk.volume.GONE:bar", "disk.volume.NEVER:value", "disk.volume.KEPT:value", "nonsense",
            "disk:ring",
        ]
        let saved: [String: Any] = [
            "combined.enabled": isEnabled, "combined.entries": entries,
            "item.disk.volume.GONE.enabled": false, "item.disk.volume.KEPT.enabled": true,
            "disk.knownVolumes": ["GONE": "Old", "KEPT": "Backup"],
        ]
        withStore(saved) { _, defaults in
            SettingsMigration.run(defaults)
            #expect(
                defaults.stringArray(forKey: "combined.entries")
                    == ["cpu:graph", "disk.volume.KEPT:value", "nonsense", "disk:ring"])
        }
    }

    /// 1.7.0 drew no Combined item when its only reading was one of these. Starter readings
    /// would put one in the menu bar.
    @Test func aCombinedLeftWithoutReadingsStaysSo() {
        let saved: [String: Any] = [
            "combined.enabled": true, "combined.entries": ["disk.volume.GONE:bar"],
            "item.disk.volume.GONE.enabled": false, "disk.knownVolumes": ["GONE": "Old"],
        ]
        withStore(saved) { _, defaults in
            SettingsMigration.run(defaults)
            #expect(defaults.stringArray(forKey: "combined.entries") == [])
            #expect(defaults.bool(forKey: "combined.keepsNoReadings"))
        }
    }

    /// No release offered a device in Combined, so there is no reading of one to take out.
    @Test func devicesReadingsAreKeptAsTheyAre() {
        let entries = ["cpu:graph", "battery.device.gone:value"]
        let saved: [String: Any] = ["combined.enabled": true, "combined.entries": entries]
        withStore(saved) { _, defaults in
            SettingsMigration.run(defaults)
            #expect(defaults.stringArray(forKey: "combined.entries") == entries)
        }
    }

    /// While every reading stays in its module, the list can keep following the readings.
    @Test(arguments: [
        ["cpu:graph", "memory:value"],
        ["cpu:graph", "battery:value", "battery.device.gone:value"],
    ])
    func combinedWhoseReadingsStayPutSavesNoList(entries: [String]) {
        withStore(["combined.enabled": true, "combined.entries": entries]) { _, defaults in
            SettingsMigration.run(defaults)
            #expect(defaults.object(forKey: "combined.dropdown") == nil)
        }
    }

    @Test(
        arguments: [
            ["combined.entries": ["cpu.gpu:ring"]],
            ["combined.enabled": false, "combined.entries": ["cpu.gpu:ring"]],
            ["combined.enabled": true],
        ] as [[String: any Sendable]])
    func combinedWithoutADropdownToKeepGetsNone(saved: [String: any Sendable]) {
        withStore(saved) { _, defaults in
            SettingsMigration.run(defaults)
            #expect(defaults.object(forKey: "combined.dropdown") == nil)
        }
    }

    @Test func choicesAlreadyMadeAreNotOverwritten() {
        let saved: [String: Any] = [
            "module.cpu.enabled": false, "module.gpu.enabled": true,
            "module.battery.enabled": false, "module.bluetooth.enabled": true,
            "dropdown.cpu.color.gpu": "#111111FF", "dropdown.gpu.color.gpu": "#222222FF",
            "combined.enabled": true, "combined.entries": ["cpu.gpu:ring"], "combined.dropdown": [String](),
        ]
        withStore(saved) { store, defaults in
            SettingsMigration.run(defaults)
            var expected = saved
            expected["settings.version"] = SettingsMigration.current
            #expect(isSame(domain(store), expected))
        }
    }

    @Test func aSecondRunChangesNothing() throws {
        try withFixture { store, defaults in
            SettingsMigration.run(defaults)
            // The user shows the cores again; a later launch must not hide them.
            defaults.set([String](), forKey: "dropdown.cpu.hidden")
            defaults.removeObject(forKey: "module.gpu.enabled")
            let before = domain(store)
            SettingsMigration.run(defaults)
            #expect(isSame(domain(store), before))
        }
    }

    /// A later version's steps must not repeat these: the user may have shown the cores since.
    @Test func aLaterVersionDoesNotRepeatTheFirstOnesSteps() {
        withStore(["settings.version": 1, "cpu.showCores": false, "module.cpu.enabled": false]) { store, defaults in
            SettingsMigration.run(defaults, upTo: 2)
            let expected: [String: Any] = ["settings.version": 2, "cpu.showCores": false, "module.cpu.enabled": false]
            #expect(isSame(domain(store), expected))
        }
    }

    @Test func aFreshInstallGetsOnlyTheVersion() {
        withStore([:]) { store, defaults in
            SettingsMigration.run(defaults)
            #expect(isSame(domain(store), ["settings.version": SettingsMigration.current]))
        }
    }

    @Test func wrongTypesAreLeftAlone() {
        let saved: [String: Any] = [
            "settings.version": "one", "module.cpu.enabled": "banana", "dropdown.cpu.color.gpu": 42,
            "cpu.showCores": "banana", "dropdown.cpu.hidden": "loadAverage",
            "combined.enabled": "yes", "combined.entries": "cpu:graph",
        ]
        withStore(saved) { store, defaults in
            SettingsMigration.run(defaults)
            let after = domain(store)
            for (key, value) in saved where key != "settings.version" {
                #expect(isSame(after[key], value), "\(key) changed")
            }
            #expect(after["combined.dropdown"] == nil)
            #expect(after["dropdown.cpu.sections"] == nil)
            // GPU reads its copy the way CPU reads the original.
            let settings = SettingsStore(defaults: defaults)
            #expect(settings.isModuleEnabled("gpu") == settings.isModuleEnabled("cpu"))
            #expect(settings.dropdownColor(featureID: "gpu", wellID: "gpu") == nil)
        }
    }

    // MARK: - Helpers

    private func shownCPUSections(_ defaults: UserDefaults) -> [String] {
        DropdownLayout.visibleIDs(
            SettingsStore(defaults: defaults).dropdownSections(featureID: "cpu", sections: cpuSections))
    }

    private func withStore(_ saved: [String: Any], _ body: (TestDefaults, UserDefaults) -> Void) {
        let store = TestDefaults()
        defer { store.cleanUp() }
        for (key, value) in saved { store.defaults.set(value, forKey: key) }
        body(store, store.defaults)
    }

    private func withFixture(_ body: (TestDefaults, UserDefaults) -> Void) throws {
        withStore(try SavedSettings.from170(), body)
    }

    /// What the store itself holds, without the system's global settings.
    private func domain(_ store: TestDefaults) -> [String: Any] {
        store.defaults.persistentDomain(forName: store.name) ?? [:]
    }

    private func isSame(_ first: Any?, _ second: Any) -> Bool {
        (first as? NSObject)?.isEqual(second as? NSObject) ?? false
    }
}
