import SystemKit

/// Microwatts per watt: millivolts × milliamps gives microwatts.
private let microwattsPerWatt = 1_000_000.0

/// Combines the raw battery readings into one snapshot. Pure, so it is tested without hardware.
///
/// - Parameters:
///   - status: The power-source API's view of the internal battery.
///   - battery: The `AppleSmartBattery` registry properties, if they could be read.
///   - adapter: The connected power adapter, if any.
///   - smcTemperature: The SMC's battery temperature, used only when the registry has none.
///   - smcSystemWatts: What the whole Mac draws by the SMC, which is current; without it, the
///     registry's figure, up to a minute old, stands in.
func makeSnapshot(
    status: PowerSourceStatus, battery: SmartBatteryProperties?, adapter: PowerAdapterDetails?,
    smcTemperature: Double?, smcSystemWatts: Double?
) -> BatterySnapshot {
    let state = chargingState(status)
    return BatterySnapshot(
        charge: chargeFraction(status), state: state, isOnACPower: status.isOnACPower,
        minutesRemaining: minutesRemaining(status, state: state),
        condition: status.healthCondition == nil ? .normal : .serviceRecommended,
        maximumCapacity: battery.flatMap(maximumCapacity), cycleCount: battery?.cycleCount, adapter: adapter,
        batteryWatts: battery.flatMap(batteryWatts),
        temperatureCelsius: battery?.temperatureCelsius ?? smcTemperature,
        systemWatts: smcSystemWatts ?? battery?.systemWatts, currentCapacity: battery?.nominalChargeCapacity,
        designCapacity: battery?.designCapacity)
}

/// Charging when on AC and charging, discharging off AC; otherwise full or holding.
private func chargingState(_ status: PowerSourceStatus) -> ChargingState {
    guard status.isOnACPower else { return .discharging }
    if status.isCharging { return .charging }
    return status.isCharged ? .charged : .notCharging
}

/// Current over maximum capacity, clamped to 0...1; 0 when the maximum is unknown.
private func chargeFraction(_ status: PowerSourceStatus) -> Double {
    guard status.maxCapacity > 0 else { return 0 }
    return min(max(Double(status.currentCapacity) / Double(status.maxCapacity), 0), 1)
}

/// The estimate that matters for `state`. IOPS reports 0 before its first estimate, so 0 is unknown.
private func minutesRemaining(_ status: PowerSourceStatus, state: ChargingState) -> Int? {
    let minutes: Int? =
        switch state {
        case .charging: status.minutesToFull
        case .discharging: status.minutesToEmpty
        case .notCharging, .charged: nil
        }
    guard let minutes, minutes > 0 else { return nil }
    return minutes
}

/// Nominal ÷ design capacity in whole percents, rounded down; never above 1.
///
/// Only a stand-in for macOS's own figure (``BatteryReading/maximumCapacity()``), which no
/// rounding of this quotient gives: matched on one Mac (Mac16,5), macOS showed 89% both at
/// 7623 ÷ 8579 (88.9%) and, two weeks later, at 7719 ÷ 8579 (90.0%). Rounding down fits the
/// later reading and never shows a battery as better than macOS does.
private func maximumCapacity(_ battery: SmartBatteryProperties) -> Double? {
    guard let design = battery.designCapacity, design > 0, let nominal = battery.nominalChargeCapacity else {
        return nil
    }
    return Double(min(nominal * 100 / design, 100)) / 100
}

/// Voltage × current in watts; positive while charging.
private func batteryWatts(_ battery: SmartBatteryProperties) -> Double? {
    guard let millivolts = battery.voltageMillivolts, let milliamps = battery.amperageMilliamps else { return nil }
    return Double(millivolts) * Double(milliamps) / microwattsPerWatt
}
