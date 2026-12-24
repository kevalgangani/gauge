import GaugeCore
import SystemKit

/// Readings outside this range (°C) are glitches or unused sensors, and are dropped.
let plausibleCelsius: ClosedRange<Double> = 1...150

/// Labels raw readings, drops implausible and ignored ones, merges duplicate names to
/// the hottest reading, and sorts by category and then label.
///
/// On Apple Silicon several PMUs publish the same HID name (`PMU tdie6`), so the merge
/// keeps one sensor per name.
func makeSensors(hid: [HIDTemperatureSensor], smc: [String: Double], labeller: SensorLabeller) -> [Sensor] {
    let readings =
        hid.map { (source: SensorSource.hid, raw: $0.name, celsius: $0.celsius) }
        + smc.map { (source: SensorSource.smc, raw: $0.key, celsius: $0.value) }
    let byID = readings.reduce(into: [String: Sensor]()) { sensors, reading in
        guard plausibleCelsius.contains(reading.celsius),
            let label = labeller.label(source: reading.source, rawName: reading.raw)
        else { return }
        let sensor = Sensor(
            id: "\(reading.source.rawValue):\(reading.raw)", rawKey: reading.raw, source: reading.source,
            label: label.name, category: label.category, celsius: reading.celsius)
        if let existing = sensors[sensor.id], existing.celsius >= sensor.celsius { return }
        sensors[sensor.id] = sensor
    }
    return byID.values.sorted(by: displaysBefore)
}

/// Display order: category, then label.
private func displaysBefore(_ lhs: Sensor, _ rhs: Sensor) -> Bool {
    if lhs.category != rhs.category { return lhs.category < rhs.category }
    return NameOrder.isBefore((lhs.label, lhs.id), (rhs.label, rhs.id))
}

/// The SMC keys worth reading: while the dropdown is closed (`includeAll` false) only
/// keys labelled CPU, GPU or SoC, which the menu bar needs; otherwise every key that isn't
/// hidden. Keeps the order of `discovered`.
func smcKeysToRead(discovered: [String], labeller: SensorLabeller, includeAll: Bool) -> [String] {
    discovered.filter { key in
        guard let label = labeller.label(source: .smc, rawName: key) else { return false }
        return includeAll || SensorCategory.hottestCategories.contains(label.category)
    }
}

/// The hottest CPU, GPU or SoC sensor; `nil` if there is none.
func hottestSensor(_ sensors: [Sensor]) -> Sensor? {
    sensors.filter { SensorCategory.hottestCategories.contains($0.category) }.max { $0.celsius < $1.celsius }
}

/// The average temperature of one category's sensors.
struct SensorGroup: Identifiable, Equatable {
    /// The category.
    let category: SensorCategory
    /// The mean of the category's readings, in °C.
    let averageCelsius: Double
    /// How many sensors the average covers.
    let count: Int

    /// The category, which is unique among groups.
    var id: SensorCategory { category }
}

/// One group per category that has sensors, in display order, leaving out `hidden`
/// categories and ``SensorCategory/other``.
func sensorGroups(_ sensors: [Sensor], hidden: Set<SensorCategory>) -> [SensorGroup] {
    SensorCategory.groupedCases.filter { !hidden.contains($0) }.compactMap { category in
        let readings = sensors.filter { $0.category == category }.map(\.celsius)
        guard !readings.isEmpty else { return nil }
        return SensorGroup(
            category: category, averageCelsius: readings.reduce(0, +) / Double(readings.count), count: readings.count)
    }
}

/// Where `fan`'s speed sits between its minimum and maximum, clamped to 0...1 (a stopped
/// fan is 0); `nil` when the range is empty or the speed isn't a number.
func fanFraction(_ fan: FanReading) -> Double? {
    let span = fan.maximumRPM - fan.minimumRPM
    guard fan.rpm.isFinite, span.isFinite, span > 0 else { return nil }
    return min(max((fan.rpm - fan.minimumRPM) / span, 0), 1)
}

/// The fan spinning fastest; `nil` if there are no fans.
func fastestFan(_ fans: [FanReading]) -> FanReading? {
    fans.max { $0.rpm < $1.rpm }
}
