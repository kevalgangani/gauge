import Foundation
import SystemKit

/// Looks up what kind of device each Bluetooth output is, in System Information's Bluetooth
/// report. The report takes about 0.1 s, so the answer comes later.
///
/// An answer is kept. A lookup that found none, because the report failed or said nothing about
/// the device, is made again only when another output has been in use since: each one makes the
/// model read the output again, which would otherwise start the next.
@MainActor
final class BluetoothOutputKinds {
    private let report: @Sendable () async throws -> Data
    private let onFound: @MainActor () -> Void
    /// The answers found, by uid.
    private var kinds: [String: BluetoothAudioKind] = [:]
    /// The uids being looked up.
    private var lookups: Set<String> = []
    /// The output last asked about, and whether looking it up has found nothing.
    private var output: String?
    private var foundNothing = false

    /// Reads the device classes from `report` and calls `onFound` each time a lookup ends.
    init(
        report: @escaping @Sendable () async throws -> Data = { try await BluetoothReport.read() },
        onFound: @escaping @MainActor () -> Void
    ) {
        self.report = report
        self.onFound = onFound
    }

    /// The kind of `device`, the output in use; ``BluetoothAudioKind/lookingUp`` until the report
    /// has been read. Ask about every output, not just Bluetooth ones, so it knows when one
    /// comes back into use.
    func kind(of device: AudioDevice) -> BluetoothAudioKind {
        if device.uid != output {
            output = device.uid
            foundNothing = false
        }
        guard device.transport == .bluetooth, !foundNothing else { return .unknown }
        if let known = kinds[device.uid] { return known }
        if lookups.insert(device.uid).inserted {
            Task { await lookUp(device) }
        }
        return .lookingUp
    }

    private func lookUp(_ device: AudioDevice) async {
        let data = try? await report()
        lookups.remove(device.uid)
        if let kind = data.flatMap({ Self.kind(of: device, in: $0) }) {
            kinds[device.uid] = kind
        } else if output == device.uid {
            foundNothing = true
        }
        onFound()
    }

    /// The kind `report` gives for `device`, nil when it gives none: found by its Bluetooth
    /// address, which macOS puts in the uid but doesn't document, else by its name, which both
    /// take from the device.
    static func kind(of device: AudioDevice, in report: Data) -> BluetoothAudioKind? {
        // Those that aren't connected too: one that has just connected can still be among them.
        let paired = BluetoothReport.devices(in: report)
        let uid = AccessoryBatteries.normalizedAddress(device.uid)
        let byAddress = paired.first { $0.address.map { !$0.isEmpty && uid.contains($0) } ?? false }
        let found = byAddress ?? paired.first { $0.name == device.name }
        return found?.minorType.map(BluetoothAudioKind.init)
    }
}
