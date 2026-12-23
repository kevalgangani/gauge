import Testing

@testable import SystemKit

@Suite struct SmartBatteryTests {
    @Test func readsNestedBatteryDataWhenTopLevelLacksIt() {
        let props = SmartBattery.parse([
            "CycleCount": 175, "Voltage": 12165, "Amperage": 0,
            "BatteryData": ["DesignCapacity": 8579, "NominalChargeCapacity": 7623],
        ])
        #expect(props.cycleCount == 175)
        #expect(props.designCapacity == 8579)
        #expect(props.nominalChargeCapacity == 7623)
        #expect(props.voltageMillivolts == 12165)
        #expect(props.amperageMilliamps == 0)
        #expect(props.temperatureCelsius == nil)
    }

    @Test func topLevelWinsOverBatteryData() {
        let props = SmartBattery.parse(["DesignCapacity": 6000, "BatteryData": ["DesignCapacity": 8579]])
        #expect(props.designCapacity == 6000)
    }

    @Test func negativeAmperageStoredUnsigned() {
        // The registry stores negative currents as UInt64 two's complement.
        let props = SmartBattery.parse(["Amperage": UInt64(bitPattern: -1520)])
        #expect(props.amperageMilliamps == -1520)
    }

    @Test func plainNegativeAmperageIsKept() {
        #expect(SmartBattery.parse(["Amperage": -1520]).amperageMilliamps == -1520)
    }

    @Test func temperatureIsHundredthsOfDegree() throws {
        let celsius = try #require(SmartBattery.parse(["Temperature": 3051]).temperatureCelsius)
        #expect(abs(celsius - 30.51) < 0.001)
    }

    /// An unpopulated sensor reads 0 °C; anything at or below 0 or above 100 is no reading.
    @Test(arguments: [(0.0, false), (-5, false), (0.01, true), (30.5, true), (100, true), (100.5, false)])
    func plausibleTemperatureIsAboveZeroAndAtMostOneHundred(_ celsius: Double, _ plausible: Bool) {
        #expect(SmartBattery.isPlausible(celsius: celsius) == plausible)
    }

    @Test func zeroRegistryTemperatureIsNoReading() {
        #expect(SmartBattery.parse(["Temperature": 0]).temperatureCelsius == nil)
        #expect(SmartBattery.parse(["Temperature": 20_000]).temperatureCelsius == nil)
    }

    /// 9485 mW is what the Mac this was written on read while plugged in with a full battery.
    @Test func systemLoadIsMilliwatts() {
        #expect(SmartBattery.parse(["PowerTelemetryData": ["SystemLoad": 9485]]).systemWatts == 9.485)
    }

    /// Nothing filled in, less than a Mac draws awake, more than its adapter and battery give
    /// together, and a negative number as the registry stores it.
    @Test(arguments: [
        (0, nil), (499, nil), (500, 0.5), (140_000, 140), (300_000, 300), (300_001, nil),
        (UInt64(bitPattern: -7446), nil),
    ])
    func implausibleSystemLoadIsNoReading(milliwatts: UInt64, watts: Double?) {
        #expect(SmartBattery.parse(["PowerTelemetryData": ["SystemLoad": milliwatts]]).systemWatts == watts)
    }

    @Test func systemLoadIsOnlyReadFromThePowerReadings() {
        #expect(SmartBattery.parse(["SystemLoad": 9485]).systemWatts == nil)
        #expect(SmartBattery.parse(["PowerTelemetryData": ["SystemPowerIn": 9485]]).systemWatts == nil)
        #expect(SmartBattery.parse(["PowerTelemetryData": ["SystemLoad": "9485"]]).systemWatts == nil)
        #expect(SmartBattery.parse(["PowerTelemetryData": 9485]).systemWatts == nil)
    }

    @Test func emptyPropertiesGiveNoValues() {
        #expect(
            SmartBattery.parse([:])
                == SmartBatteryProperties(
                    cycleCount: nil, designCapacity: nil, nominalChargeCapacity: nil, voltageMillivolts: nil,
                    amperageMilliamps: nil, temperatureCelsius: nil))
    }

    @Test(.tags(.hardware), .enabled(if: !skipHardware && PowerSources.internalBattery() != nil))
    func realBatteryIsPlausible() throws {
        let props = try SmartBattery.read()
        #expect((props.cycleCount ?? 0) >= 0)
        #expect((props.designCapacity ?? 0) > 0)
    }
}
