import GaugeCore
import SystemKit
import Testing

@testable import BatteryFeature

/// An IOPS status with the Mac16,5 defaults: 80 %, on AC power, not charging.
private func status(
    current: Int = 80, max: Int = 100, ac: Bool = true, charging: Bool = false, charged: Bool = false,
    toEmpty: Int? = 0, toFull: Int? = 0, health: String? = nil
) -> PowerSourceStatus {
    PowerSourceStatus(
        currentCapacity: current, maxCapacity: max, isOnACPower: ac, isCharging: charging, isCharged: charged,
        minutesToEmpty: toEmpty, minutesToFull: toFull, healthCondition: health)
}

/// Registry properties with the Mac16,5 defaults.
private func battery(
    design: Int? = 8579, nominal: Int? = 7623, voltage: Int? = 12165, amperage: Int? = 0,
    temperature: Double? = nil
) -> SmartBatteryProperties {
    SmartBatteryProperties(
        cycleCount: 175, designCapacity: design, nominalChargeCapacity: nominal, voltageMillivolts: voltage,
        amperageMilliamps: amperage, temperatureCelsius: temperature)
}

private func snapshot(
    _ status: PowerSourceStatus, battery: SmartBatteryProperties? = battery(), smc: Double? = nil,
    smcWatts: Double? = nil
) -> BatterySnapshot {
    makeSnapshot(status: status, battery: battery, adapter: nil, smcTemperature: smc, smcSystemWatts: smcWatts)
}

@Suite struct BatterySnapshotBuilderTests {
    @Test func readsTheCycleCountAndCharge() {
        let snap = snapshot(status())
        #expect(snap.cycleCount == 175)
        #expect(snap.charge == 0.8)
    }

    @Test func keepsTheCapacitiesForHealth() {
        let snap = snapshot(status(), battery: battery(design: 8694, nominal: 7905))
        #expect(snap.designCapacity == 8694 && snap.currentCapacity == 7905)
        #expect(snapshot(status(), battery: nil).designCapacity == nil)
    }

    /// 7719 ÷ 8579 is 89.97%, which macOS showed as 89%.
    @Test(arguments: [
        (8579, 7719, 0.89), (8579, 7623, 0.88), (8579, 8579, 1), (8579, 9000, 1), (100, 29, 0.29), (100, 0, 0),
    ])
    func maximumCapacityRoundsDownToAWholePercent(design: Int, nominal: Int, expected: Double) {
        let snap = snapshot(status(), battery: battery(design: design, nominal: nominal))
        #expect(snap.maximumCapacity == expected)
        #expect(snap.maximumCapacity.map { Formatters.percent($0) } == Formatters.percent(expected))
    }

    @Test func stateFromFlags() {
        #expect(snapshot(status(ac: false, charging: false)).state == .discharging)
        #expect(snapshot(status(ac: true, charging: true)).state == .charging)
        #expect(snapshot(status(ac: true, charging: false, charged: true)).state == .charged)
        #expect(snapshot(status(ac: true, charging: false, charged: false)).state == .notCharging)
        #expect(snapshot(status(ac: true)).isOnACPower)
        #expect(!snapshot(status(ac: false)).isOnACPower)
    }

    @Test func minutesFollowState() {
        #expect(snapshot(status(ac: true, charging: true, toEmpty: 192, toFull: 38)).minutesRemaining == 38)
        #expect(snapshot(status(ac: false, toEmpty: 192, toFull: 38)).minutesRemaining == 192)
        #expect(snapshot(status(ac: true, toEmpty: 192, toFull: 38)).minutesRemaining == nil)
        #expect(snapshot(status(ac: true, charged: true, toEmpty: 192, toFull: 38)).minutesRemaining == nil)
    }

    @Test func zeroMinutesMeansUnknown() {
        // IOPS reports 0 before its first estimate.
        #expect(snapshot(status(ac: false, toEmpty: 0)).minutesRemaining == nil)
        #expect(snapshot(status(ac: true, charging: true, toFull: 0)).minutesRemaining == nil)
    }

    @Test func batteryWattsIsVoltageTimesAmperage() throws {
        let watts = try #require(snapshot(status(), battery: battery(amperage: -1520)).batteryWatts)
        #expect(abs(watts - -18.49) < 0.01)
        #expect(snapshot(status(), battery: battery(amperage: nil)).batteryWatts == nil)
        #expect(snapshot(status(), battery: nil).batteryWatts == nil)
    }

    @Test func theWholeMacsDrawPrefersTheSMCThenTheRegistry() {
        let properties = SmartBatteryProperties(
            cycleCount: nil, designCapacity: nil, nominalChargeCapacity: nil, voltageMillivolts: nil,
            amperageMilliamps: nil, temperatureCelsius: nil, systemWatts: 9.485)
        #expect(snapshot(status(), battery: properties, smcWatts: 26.5).systemWatts == 26.5)
        #expect(snapshot(status(ac: false), battery: properties, smcWatts: 26.5).systemWatts == 26.5)
        #expect(snapshot(status(), battery: nil, smcWatts: 26.5).systemWatts == 26.5)
        #expect(snapshot(status(), battery: properties).systemWatts == 9.485)
        #expect(snapshot(status(), battery: battery()).systemWatts == nil)
        #expect(snapshot(status(), battery: nil).systemWatts == nil)
    }

    @Test func conditionServiceRecommendedWhenHealthConditionSet() {
        #expect(snapshot(status(health: "Check Battery")).condition == .serviceRecommended)
        #expect(snapshot(status(health: nil)).condition == .normal)
    }

    @Test func temperaturePrefersRegistryThenSMC() {
        #expect(snapshot(status(), battery: battery(temperature: 30.51), smc: 33).temperatureCelsius == 30.51)
        #expect(snapshot(status(), battery: battery(temperature: nil), smc: 33).temperatureCelsius == 33)
        #expect(snapshot(status(), battery: nil, smc: 33).temperatureCelsius == 33)
        #expect(snapshot(status(), battery: battery(temperature: nil), smc: nil).temperatureCelsius == nil)
    }

    @Test func missingDesignCapacityGivesNilMaximum() {
        #expect(snapshot(status(), battery: battery(design: nil)).maximumCapacity == nil)
        #expect(snapshot(status(), battery: battery(design: 0)).maximumCapacity == nil)
        #expect(snapshot(status(), battery: battery(nominal: nil)).maximumCapacity == nil)
        #expect(snapshot(status(), battery: nil).maximumCapacity == nil)
    }

    @Test func chargeClampsAndHandlesZeroMax() {
        #expect(snapshot(status(current: 105, max: 100)).charge == 1.0)
        #expect(snapshot(status(current: 50, max: 0)).charge == 0)
    }

    @Test func adapterIsPassedThrough() {
        let adapter = PowerAdapterDetails(watts: 140, name: "140W USB-C Power Adapter")
        let snap = makeSnapshot(
            status: status(), battery: nil, adapter: adapter, smcTemperature: nil, smcSystemWatts: nil)
        #expect(snap.adapter == adapter)
    }
}
