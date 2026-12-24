import Foundation

/// What kind of accessory a Bluetooth device is, which picks its symbol.
public enum DeviceKind: String, Sendable, Codable, Equatable {
    case mouse, keyboard, trackpad, headphones, other

    /// The kind for the report's `device_minorType`, such as `Mouse` or `Headphones`.
    init(minorType: String?) {
        switch minorType {
        case "Mouse": self = .mouse  // not a text: the report's word.
        case "Keyboard": self = .keyboard  // not a text: the report's word.
        case "Trackpad": self = .trackpad  // not a text: the report's word.
        case "Headphones", "Headset": self = .headphones  // not a text: the report's word.
        default: self = .other
        }
    }
}

/// A connected Bluetooth device and its battery. Only made for a device with a usable
/// level: its own battery, or at least one earbud.
public struct DeviceBattery: Sendable, Equatable, Identifiable {
    /// The Bluetooth address, lowercased with `:` separators; stable across reconnects.
    public let id: String
    /// The name the user gave the device, as macOS shows it.
    public let name: String
    public let kind: DeviceKind
    /// The device's single battery (mouse, keyboard…), 0…1.
    public let main: Double?
    /// The left and right earbuds, 0…1.
    public let left: Double?
    public let right: Double?
    /// The charging case, 0…1. Never drives ``level``: buds in their case aren't in use.
    public let caseLevel: Double?

    /// The value the menu bar shows: the device's battery, or the lower earbud.
    public let level: Double

    /// Creates a device, or `nil` when it has no usable level.
    public init?(
        id: String, name: String, kind: DeviceKind, main: Double? = nil, left: Double? = nil,
        right: Double? = nil, caseLevel: Double? = nil
    ) {
        guard let level = main ?? [left, right].compactMap(\.self).min() else { return nil }
        self.id = id
        self.name = name
        self.kind = kind
        self.main = main
        self.left = left
        self.right = right
        self.caseLevel = caseLevel
        self.level = level
    }
}
