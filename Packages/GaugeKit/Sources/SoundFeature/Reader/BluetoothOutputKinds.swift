import Foundation
import SystemKit

/// Looks up what kind of device each Bluetooth output is, once per output, in System
/// Information's Bluetooth report. The report takes about 0.1 s, so the answer comes later.
@MainActor
final class BluetoothOutputKinds {
    private let report: @Sendable () async throws -> Data
    private let onFound: @MainActor () -> Void
    private var kinds: [String: BluetoothAudioKind] = [:]

    /// One paired device in the report.
    private struct Entry {
        let name: String
        let address: String
        let minorType: String?
    }

    /// Reads the device classes from `report` and calls `onFound` each time a lookup ends.
    init(
        report: @escaping @Sendable () async throws -> Data = { try await BluetoothReport.read() },
        onFound: @escaping @MainActor () -> Void
    ) {
        self.report = report
        self.onFound = onFound
    }

    /// The kind of `device`; ``BluetoothAudioKind/lookingUp`` until the report has been read.
    func kind(of device: AudioDevice) -> BluetoothAudioKind {
        if let known = kinds[device.uid] { return known }
        kinds[device.uid] = .lookingUp
        Task {
            let data = try? await report()
            kinds[device.uid] = data.map { Self.kind(of: device, in: $0) } ?? .unknown
            onFound()
        }
        return .lookingUp
    }

    /// The kind `report` gives for `device`: found by its Bluetooth address, which macOS puts in
    /// the uid but doesn't document, else by its name, which both take from the device.
    static func kind(of device: AudioDevice, in report: Data) -> BluetoothAudioKind {
        let entries = entries(in: report)
        let uid = AccessoryBatteries.normalizedAddress(device.uid)
        let byAddress = entries.first { !$0.address.isEmpty && uid.contains($0.address) }
        let entry = byAddress ?? entries.first { $0.name == device.name }
        return BluetoothAudioKind(minorType: entry?.minorType)
    }

    /// Every paired device in the report, connected or not: one that just connected may still be
    /// listed as disconnected.
    private static func entries(in report: Data) -> [Entry] {
        guard let root = try? JSONSerialization.jsonObject(with: report) as? [String: Any],
            let sections = root["SPBluetoothDataType"] as? [[String: Any]]
        else { return [] }
        let lists = sections.flatMap { section in
            ["device_connected", "device_not_connected"].compactMap { section[$0] as? [[String: [String: Any]]] }
        }
        return lists.joined().flatMap { entry in
            entry.map { name, fields in
                let address = (fields["device_address"] as? String).map(AccessoryBatteries.normalizedAddress)
                return Entry(name: name, address: address ?? "", minorType: fields["device_minorType"] as? String)
            }
        }
    }
}
