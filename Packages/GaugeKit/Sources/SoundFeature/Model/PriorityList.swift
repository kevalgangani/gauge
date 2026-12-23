import Foundation
import GaugeCore
import SystemKit

/// The devices of one side, outputs or inputs, in the order the user prefers them. The highest
/// one that is connected is the one to use.
struct PriorityList: Equatable, Sendable {
    /// How many devices it holds. Settings shows each in a row 30 points high, so 30 fill the
    /// height of a MacBook's screen: about as many as can still be dragged into order.
    static let capacity = 30

    private(set) var entries: [PriorityEntry]

    init(_ entries: [PriorityEntry]) {
        self.entries = entries
    }

    /// The first list, made from the `connected` devices.
    ///
    /// The device in use comes first, so having a list changes nothing the user hears. The others
    /// come in the order they would best take over from it, by ``Standing``.
    init(connected: [AudioDevice], inUse: String?) {
        let others = connected.filter { $0.uid != inUse }
        let ranked = Standing.allCases.flatMap { standing in others.filter { Standing($0) == standing } }
        entries = (connected.filter { $0.uid == inUse } + ranked).map(PriorityEntry.init)
    }

    /// The highest device in `connected`, a set of uids; nil when it holds none of them, which
    /// leaves the choice to macOS.
    func best(among connected: Set<String>) -> String? {
        entries.first { connected.contains($0.uid) }?.uid
    }

    func contains(_ uid: String) -> Bool {
        entries.contains { $0.uid == uid }
    }

    /// Takes over the names the `connected` devices have now. The others keep their last one.
    mutating func rename(from connected: [AudioDevice]) {
        for device in connected {
            guard let index = entries.firstIndex(where: { $0.uid == device.uid }) else { continue }
            entries[index] = PriorityEntry(device)
        }
    }

    /// Adds a `device` seen for the first time; `connected` are the uids connected now, and
    /// `macOSChose` is whether macOS switched to it by itself.
    ///
    /// - One macOS chose goes just above the highest connected device: it is used now, and
    ///   devices the user prefers but has unplugged still come before it when they return.
    /// - Another goes below that device, so it doesn't take over, and below every other real one,
    ///   since the user has ranked those. It stays above the virtual devices at the end.
    /// - A virtual or aggregate device goes last whoever chose it: it plays into other software
    ///   or devices, so using it is for the user to decide.
    mutating func add(_ device: AudioDevice, macOSChose: Bool, connected: Set<String>) {
        guard !contains(device.uid) else { return }
        let new = PriorityEntry(device)
        let highest = entries.firstIndex { connected.contains($0.uid) }
        let endOfReal = entries.lastIndex { !$0.isVirtual }.map { $0 + 1 } ?? 0
        if new.isVirtual {
            entries.append(new)
        } else if macOSChose, let highest {
            entries.insert(new, at: highest)
        } else {
            entries.insert(new, at: max(endOfReal, highest.map { $0 + 1 } ?? 0))
        }
        trim(keeping: connected.union([device.uid]))
    }

    /// Moves the device `uid` to `index`.
    mutating func move(_ uid: String, to index: Int) {
        let order = MenuBarOrder.moving(uid, to: index, in: entries.map(\.uid))
        entries = order.compactMap { uid in entries.first { $0.uid == uid } }
    }

    mutating func remove(_ uid: String) {
        entries.removeAll { $0.uid == uid }
    }

    /// Drops devices over ``capacity`` from the bottom, never a connected one. The lowest is the
    /// one the user would miss least: it is used only when everything above it is missing.
    private mutating func trim(keeping connected: Set<String>) {
        while entries.count > Self.capacity, let lowest = entries.lastIndex(where: { !connected.contains($0.uid) }) {
            entries.remove(at: lowest)
        }
    }

    /// How well a device would take over from the one in use, best first.
    private enum Standing: CaseIterable {
        /// Plugged in or paired by the user for its sound: a headset, an audio interface.
        case chosen
        /// The Mac's own speakers or microphone, always there and always heard.
        case builtIn
        /// Comes with a screen that may have no speakers, or plays in another room.
        case elsewhere
        /// Makes no sound of its own.
        case virtual

        init(_ device: AudioDevice) {
            switch device.transport {
            case .usb, .bluetooth, .thunderbolt, .other: self = .chosen
            case .builtIn: self = .builtIn
            case .hdmi, .displayPort, .airPlay: self = .elsewhere
            case .virtual, .aggregate: self = .virtual
            }
        }
    }
}

extension PriorityEntry {
    init(_ device: AudioDevice) {
        self.init(
            uid: device.uid, name: device.name, isVirtual: [.virtual, .aggregate].contains(device.transport))
    }
}
