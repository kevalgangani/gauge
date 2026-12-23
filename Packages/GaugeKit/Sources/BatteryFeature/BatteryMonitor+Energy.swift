import GaugeUI

/// The Energy Use tile's sampling: which readings it needs, and when.
extension BatteryMonitor {
    /// Copies the tile's options into the model, and starts or stops its readings: they are
    /// taken only while the dropdown is open and shows the tile. A Mac without a battery has
    /// no Battery dropdown, only its devices' own, so it takes none.
    func updateEnergySampling() {
        energy.limit = preferences.topProcessCount
        energy.groupsProcesses = preferences.groupsProcesses
        let isShown = dropdownCustomization?.isShown(BatteryDropdown.energyID) ?? true
        if hasBattery, isDetailOpen, isShown, preferences.topProcessCount > 0 {
            energy.open()
        } else if energy.isOpen {
            energy.close()
        }
    }

    /// Takes a reading on the sampler's tick. Whether to is asked again each time, as Edit
    /// Dropdown can show or hide the tile while the dropdown is open.
    func sampleEnergy() async {
        updateEnergySampling()
        await energy.sample()
    }

    /// Measures the next readings from the next one, not from the one before a pause.
    public func resetBaseline() {
        energy.resetBaseline()
    }
}
