import Foundation

/// A Bluetooth device remembered by ``SettingsStore/knownDevices``.
public struct KnownDevice: Codable, Sendable, Equatable {
    /// The device's name, as macOS showed it when last seen.
    public let name: String
    /// Its kind, as the Battery feature names it (`mouse`, `headphones`…).
    public let kind: String

    /// Creates a remembered device.
    public init(name: String, kind: String) {
        self.name = name
        self.kind = kind
    }

    /// Reads a saved device; a missing kind reads as empty, so an older or newer save still reads.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try container.decode(String.self, forKey: .name)
        kind = try container.decodeIfPresent(String.self, forKey: .kind) ?? ""
    }
}

/// Typed, `UserDefaults`-backed user settings.
@MainActor
public final class SettingsStore {
    private static let intervalKey = "sampling.intervalSeconds"
    private nonisolated static let temperatureUnitKey = "display.temperatureUnit"

    private static let keepsHistoryKey = "history.enabled"
    private static let hasSeenWelcomeKey = "hasSeenWelcome"
    private static let menuBarOrderKey = "menuBar.order"
    private static let knownDevicesKey = "devices.known"
    private static let spacersKey = "menuBar.spacers"

    let defaults: UserDefaults
    /// The last decoded ``knownDevices`` and the data they came from, so reading them on
    /// every sampler tick doesn't decode JSON each time.
    private var decodedKnownDevices: (data: Data, devices: [String: KnownDevice])?

    /// Creates a store reading and writing `defaults`.
    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Whether the item with `itemID` is enabled, or `default` if never set.
    public func isEnabled(itemID: String, default fallback: Bool) -> Bool {
        let key = Self.enabledKey(itemID)
        guard defaults.object(forKey: key) != nil else { return fallback }
        return defaults.bool(forKey: key)
    }

    /// Persists whether the item with `itemID` is enabled.
    public func setEnabled(_ isOn: Bool, itemID: String) {
        defaults.set(isOn, forKey: Self.enabledKey(itemID))
    }

    /// The display style chosen for `itemID`, or `default` if never set or unrecognised.
    public func style(itemID: String, default fallback: MenuBarStyle) -> MenuBarStyle {
        defaults.string(forKey: Self.styleKey(itemID)).flatMap(MenuBarStyle.init(rawValue:))
            ?? fallback
    }

    /// Persists the display style for `itemID`.
    public func setStyle(_ style: MenuBarStyle, itemID: String) {
        defaults.set(style.rawValue, forKey: Self.styleKey(itemID))
    }

    /// Whether the value is shown beside a graph, ring or bar for `itemID`. Defaults to false.
    public func showValue(itemID: String) -> Bool {
        defaults.bool(forKey: Self.showValueKey(itemID))
    }

    /// Persists whether the value is shown beside the graphic for `itemID`.
    public func setShowValue(_ isOn: Bool, itemID: String) {
        defaults.set(isOn, forKey: Self.showValueKey(itemID))
    }

    /// Whether the warning is enabled for `itemID`, or `default` if never set.
    public func warningEnabled(itemID: String, default fallback: Bool) -> Bool {
        let key = Self.warningEnabledKey(itemID)
        guard defaults.object(forKey: key) != nil else { return fallback }
        return defaults.bool(forKey: key)
    }

    /// Persists whether the warning is enabled for `itemID`.
    public func setWarningEnabled(_ isOn: Bool, itemID: String) {
        defaults.set(isOn, forKey: Self.warningEnabledKey(itemID))
    }

    /// The warning threshold for `itemID`: the rule's default if never set or not a
    /// finite number, otherwise the stored value clamped into the rule's range.
    public func warningThreshold(itemID: String, rule: WarningRule) -> Double {
        let key = Self.warningThresholdKey(itemID)
        guard let stored = defaults.object(forKey: key) as? Double, stored.isFinite else {
            return rule.defaultThreshold
        }
        return min(max(stored, rule.range.lowerBound), rule.range.upperBound)
    }

    /// Persists the warning threshold for `itemID`.
    public func setWarningThreshold(_ threshold: Double, itemID: String) {
        defaults.set(threshold, forKey: Self.warningThresholdKey(itemID))
    }

    /// How often Gauge samples. A missing value reads as ``UpdateFrequency/medium``; any
    /// other stored interval reads as the nearest speed (the older 1, 2 and 5 seconds become
    /// Fast, Medium and Very Slow).
    public var updateFrequency: UpdateFrequency {
        get {
            guard let stored = defaults.object(forKey: Self.intervalKey) as? Int else {
                return .defaultValue
            }
            return UpdateFrequency(nearestSeconds: stored)
        }
        set { defaults.set(newValue.seconds, forKey: Self.intervalKey) }
    }

    /// Sampling interval: ``updateFrequency``'s. Assigning an interval that is not one of
    /// the speeds is ignored: nothing is stored and the current value is kept.
    public var interval: Duration {
        get { updateFrequency.interval }
        set {
            let seconds = Int(newValue.components.seconds)
            guard newValue == .seconds(seconds), let frequency = UpdateFrequency(rawValue: seconds) else { return }
            updateFrequency = frequency
        }
    }

    /// The menu bar items' ids, left to right, as arranged in Settings. Empty until the
    /// user moves an item, or when the stored value isn't a list of strings; see
    /// ``MenuBarOrder`` for how it applies.
    public var menuBarOrder: [String] {
        get { defaults.stringArray(forKey: Self.menuBarOrderKey) ?? [] }
        set { defaults.set(newValue, forKey: Self.menuBarOrderKey) }
    }

    /// The instances of the menu bar item `templateID` (see ``MenuBarInstanceID``), in the
    /// order they were added: none while the item is off (``isEnabled(itemID:default:)``),
    /// otherwise the saved list, or just the template's own id when none is saved, as for
    /// settings saved before instances existed. Saved ids of other templates and repeats
    /// are ignored.
    public func instanceIDs(templateID: String, default fallback: Bool) -> [String] {
        isEnabled(itemID: templateID, default: fallback) ? savedInstanceIDs(templateID: templateID) : []
    }

    /// The instances the item has while it is shown, also when it is hidden now: those saved, or its
    /// own.
    public func savedInstanceIDs(templateID: String) -> [String] {
        var seen: Set<String> = []
        let stored = (defaults.stringArray(forKey: Self.instancesKey(templateID)) ?? []).filter {
            MenuBarInstanceID.templateID(of: $0) == templateID && seen.insert($0).inserted
        }
        return stored.isEmpty ? [templateID] : stored
    }

    /// Persists the instances of `templateID`, turning the item on, or off when `ids` is
    /// empty. An item turned off this way comes back as one instance when turned on again.
    public func setInstanceIDs(_ ids: [String], templateID: String) {
        setEnabled(!ids.isEmpty, itemID: templateID)
        if ids.isEmpty {
            defaults.removeObject(forKey: Self.instancesKey(templateID))
        } else {
            defaults.set(ids, forKey: Self.instancesKey(templateID))
        }
    }

    /// Whether the module (feature) `id` is on. A module that is off shows none of its
    /// items and doesn't run, but keeps its instances for when it is turned on. Defaults to on,
    /// unless registered otherwise (``registerModuleDefault(_:_:)``).
    public func isModuleEnabled(_ id: FeatureID) -> Bool {
        defaults.flag(forKey: Self.moduleEnabledKey(id), default: true)
    }

    /// Sets what ``isModuleEnabled(_:)`` answers for a module nobody has switched. Nothing is
    /// saved: it is registered for this run.
    public func registerModuleDefault(_ isOn: Bool, _ id: FeatureID) {
        defaults.register(defaults: [Self.moduleEnabledKey(id): isOn])
    }

    /// Persists whether the module `id` is on.
    public func setModuleEnabled(_ isOn: Bool, _ id: FeatureID) {
        defaults.set(isOn, forKey: Self.moduleEnabledKey(id))
    }

    /// The ids of the menu bar spacers, in the order they were added. Ids that aren't
    /// spacers' are ignored.
    public var spacerIDs: [String] {
        get { (defaults.stringArray(forKey: Self.spacersKey) ?? []).filter(MenuBarInstanceID.isSpacer) }
        set { defaults.set(newValue, forKey: Self.spacersKey) }
    }

    /// How wide the spacer `id` is. Defaults to regular, also for an unrecognised value.
    public func spacerWidth(id: String) -> MenuBarSpacerWidth {
        defaults.string(forKey: Self.spacerWidthKey(id)).flatMap(MenuBarSpacerWidth.init(rawValue:)) ?? .regular
    }

    /// Persists how wide the spacer `id` is.
    public func setSpacerWidth(_ width: MenuBarSpacerWidth, id: String) {
        defaults.set(width.rawValue, forKey: Self.spacerWidthKey(id))
    }

    /// The colour, graph width and text of the instance `itemID`; ``MenuBarAppearance/standard``
    /// for anything never set or unrecognised.
    public func appearance(itemID: String) -> MenuBarAppearance {
        appearance(keyPrefix: "item.\(itemID)")
    }

    /// Persists the instance's appearance. Standard values are removed rather than stored.
    public func setAppearance(_ appearance: MenuBarAppearance, itemID: String) {
        setAppearance(appearance, keyPrefix: "item.\(itemID)")
    }

    /// The appearance stored under `<prefix>.color`, `.graphWidth`, `.textSize` and `.textWeight`.
    func appearance(keyPrefix prefix: String) -> MenuBarAppearance {
        func value<Value: RawRepresentable<String>>(_ key: String) -> Value? {
            defaults.string(forKey: "\(prefix).\(key)").flatMap { Value(rawValue: $0) }
        }
        return MenuBarAppearance(
            color: defaults.string(forKey: "\(prefix).color").flatMap(RGBAColor.init(hex:)),
            graphWidth: value("graphWidth") ?? .regular,
            textSize: value("textSize") ?? .regular,
            textWeight: value("textWeight"))
    }

    /// Persists an appearance under `prefix`, as ``appearance(keyPrefix:)`` reads it.
    func setAppearance(_ appearance: MenuBarAppearance, keyPrefix prefix: String) {
        store(appearance.color?.hex, forKey: "\(prefix).color")
        store(appearance.graphWidth == .regular ? nil : appearance.graphWidth.rawValue, forKey: "\(prefix).graphWidth")
        store(appearance.textSize == .regular ? nil : appearance.textSize.rawValue, forKey: "\(prefix).textSize")
        store(appearance.textWeight?.rawValue, forKey: "\(prefix).textWeight")
    }

    /// Removes the settings of the instance `itemID` alone (its style, value, appearance or
    /// spacer width), after it was removed from the menu bar. Warning settings are the
    /// template's and stay.
    public func removeInstanceSettings(itemID: String) {
        for key in [
            Self.styleKey(itemID), Self.showValueKey(itemID), Self.colorKey(itemID), Self.graphWidthKey(itemID),
            Self.textSizeKey(itemID), Self.textWeightKey(itemID), Self.spacerWidthKey(itemID),
        ] {
            defaults.removeObject(forKey: key)
        }
    }

    private func store(_ value: String?, forKey key: String) {
        if let value {
            defaults.set(value, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }

    /// Bluetooth devices seen with a battery, by address, so one that is chosen but not
    /// connected can still be named. Empty when unset or unreadable.
    public var knownDevices: [String: KnownDevice] {
        get {
            guard let data = defaults.data(forKey: Self.knownDevicesKey) else { return [:] }
            // Compared by content, so a write through another store or `defaults` still shows.
            if let decoded = decodedKnownDevices, decoded.data == data { return decoded.devices }
            let devices = StoredJSON.dictionary(
                KnownDevice.self, from: data, key: Self.knownDevicesKey, defaults: defaults)
            decodedKnownDevices = (data, devices)
            return devices
        }
        set {
            guard let data = try? JSONEncoder().encode(newValue) else { return }
            defaults.set(data, forKey: Self.knownDevicesKey)
        }
    }

    /// Whether long-term history is recorded. Defaults to true.
    public var keepsHistory: Bool {
        get {
            guard defaults.object(forKey: Self.keepsHistoryKey) != nil else { return true }
            return defaults.bool(forKey: Self.keepsHistoryKey)
        }
        set { defaults.set(newValue, forKey: Self.keepsHistoryKey) }
    }

    /// Whether the user has finished the Welcome window. Defaults to false.
    public var hasSeenWelcome: Bool {
        get { defaults.bool(forKey: Self.hasSeenWelcomeKey) }
        set { defaults.set(newValue, forKey: Self.hasSeenWelcomeKey) }
    }

    /// Display unit for temperatures. Defaults to Celsius, including when the
    /// stored value is unrecognised.
    public var temperatureUnit: TemperatureUnit {
        get { Self.currentTemperatureUnit(in: defaults) }
        set { defaults.set(newValue.rawValue, forKey: Self.temperatureUnitKey) }
    }

    /// The stored temperature unit, readable from any thread (menu bar threshold formatters
    /// are `@Sendable`). Reads the same key as ``temperatureUnit``, with the same fallback.
    public nonisolated static func currentTemperatureUnit(in defaults: UserDefaults = .standard)
        -> TemperatureUnit
    {
        defaults.string(forKey: temperatureUnitKey).flatMap(TemperatureUnit.init(rawValue:)) ?? .celsius
    }

    private static func styleKey(_ itemID: String) -> String { "item.\(itemID).style" }

    private static func instancesKey(_ templateID: String) -> String { "item.\(templateID).instances" }

    private static func moduleEnabledKey(_ id: FeatureID) -> String { "module.\(id.rawValue).enabled" }

    private static func spacerWidthKey(_ id: String) -> String { "item.\(id).spacerWidth" }

    private static func colorKey(_ itemID: String) -> String { "item.\(itemID).color" }

    private static func graphWidthKey(_ itemID: String) -> String { "item.\(itemID).graphWidth" }

    private static func textSizeKey(_ itemID: String) -> String { "item.\(itemID).textSize" }

    private static func textWeightKey(_ itemID: String) -> String { "item.\(itemID).textWeight" }

    private static func enabledKey(_ itemID: String) -> String { "item.\(itemID).enabled" }

    private static func showValueKey(_ itemID: String) -> String { "item.\(itemID).showValue" }

    private static func warningEnabledKey(_ itemID: String) -> String {
        "item.\(itemID).warning.enabled"
    }

    private static func warningThresholdKey(_ itemID: String) -> String {
        "item.\(itemID).warning.threshold"
    }
}
