import GaugeUI

/// The Energy use section's sampling: which readings it needs, and when.
extension BatteryMonitor {
    /// Copies the section's options into the model, and starts or stops its readings: they are
    /// taken only while the dropdown is open and shows the section. A Mac without a battery has
    /// no Battery dropdown, so it takes none.
    func updateEnergySampling() {
        energy.limit = preferences.processes.topProcessCount
        energy.groupsProcesses = preferences.processes.groupsProcesses
        let isShown = dropdownCustomization?.isShown(BatteryDropdown.energyID) ?? true
        if isAvailable, isDetailOpen, isShown, preferences.processes.topProcessCount > 0 {
            energy.open(once: !isDropdownOpen)
        } else if energy.isOpen {
            energy.close()
        }
    }

    /// Takes a reading on the sampler's tick. Whether to is asked again each time, as Edit
    /// Dropdown can show or hide the section while the dropdown is open.
    func sampleEnergy() async {
        updateEnergySampling()
        await energy.sample()
    }

    /// Measures the next readings from the next one, not from the one before a pause.
    public func resetBaseline() {
        energy.resetBaseline()
    }
}
