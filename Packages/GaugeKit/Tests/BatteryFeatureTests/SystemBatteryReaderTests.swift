import Testing

@testable import BatteryFeature

@Suite struct SystemBatteryReaderTests {
    /// Desktops never need the SMC, so creating a reader or asking whether there is a
    /// battery must not open it.
    @Test func doesNotOpenTheSMCUntilABatteryIsRead() {
        let reader = SystemBatteryReader()
        #expect(!reader.hasOpenedSMC)
        _ = reader.hasBattery()
        #expect(!reader.hasOpenedSMC)
    }

    @Test(.enabled(if: !SystemBatteryReader().hasBattery(), "Runs only on Macs without a battery"))
    func readWithoutABatteryNeverOpensTheSMC() {
        let reader = SystemBatteryReader()
        #expect(throws: (any Error).self) { try reader.read() }
        #expect(!reader.hasOpenedSMC)
    }
}
