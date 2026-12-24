import CoreAudio
import Foundation
import GaugeCore
import Observation
import SystemKit

/// One priority list, for outputs or microphones: while on, when a device connects or
/// disconnects, the highest connected device in the list becomes the one in use.
///
/// - Only connecting and disconnecting switch. Picking another device by hand stays until the
///   next one comes or goes, and so does the one in use when this is turned on or Gauge starts.
///   A pick made in Gauge also calls off a switch that was already waiting.
/// - The list is made when this is first turned on, and kept up from then on. A list saved
///   before that is ignored: Gauge 1.6.6 made one for everybody, which nobody put in order.
/// - A device seen for the first time waits ``settleDelay``, to see whether macOS switches to
///   it, before ``PriorityList/add(_:macOSChose:connected:)`` gives it its place. While it
///   waits, priority doesn't switch away from it.
/// - Unplugged devices stay in the list, remembered by name, until removed.
@MainActor
@Observable
final class DevicePriorityModel {
    private static let logger = Log.logger(category: "sound")
    /// How long a new device waits to see whether macOS switches to it. In one Mac's log macOS
    /// switched to AirPods seven times in three days, 0.08 to 0.56 s after they appeared. Waiting
    /// nearly three times the longest costs nothing, as a device macOS chose plays meanwhile,
    /// while deciding too early would take the sound away from it.
    static let settleDelay: TimeInterval = 1.5
    /// How long to gather changes before switching. The same log shows a headset's devices coming
    /// 1 to 9 ms apart, macOS's own switch about 0.05 s after them at most, and the microphone
    /// and the headset's final mode after about 0.2 s. Switching after all that makes the list's
    /// choice the last one, and is still quick after a device is unplugged.
    static let switchDelay: TimeInterval = 0.3

    /// Which side it is for.
    let scope: AudioScope
    private var list: PriorityList {
        didSet { if list != oldValue { save() } }
    }
    /// The devices in order, first preferred.
    var entries: [PriorityEntry] { list.entries }
    /// The uids connected now.
    private(set) var connected: Set<String> = []
    /// The device in use now.
    private(set) var currentUID: String?
    /// Whether it switches devices.
    var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: key("enabled"))
            guard isEnabled else { return }
            startListIfNeeded()
            // Even with no devices read yet, so a list from before the first time never returns.
            save()
        }
    }

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let select: @MainActor (String) throws -> Void
    @ObservationIgnored private let after: Scheduler
    @ObservationIgnored private var devices: [AudioDevice] = []
    /// The uids that were connected at the last reading that wasn't only a look; nil before the first.
    @ObservationIgnored private var known: Set<String>?
    /// Whether the devices were last read only to be looked at, so nothing is switched.
    @ObservationIgnored private var isOnlyLooking = false
    @ObservationIgnored private var settling: Set<String> = []
    @ObservationIgnored private var switchPending = false
    /// Whether the user picked the device in use since the last one came or went.
    @ObservationIgnored private var isPickedByHand = false

    /// Runs an action once a number of seconds has passed.
    typealias Scheduler = @MainActor (TimeInterval, @escaping @MainActor () -> Void) -> Void

    /// The one that really waits.
    static func afterInRealTime(_ delay: TimeInterval, _ action: @escaping @MainActor () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { MainActor.assumeIsolated(action) }
    }

    /// A list for `scope`; `select` makes the device with a uid the one in use, and `after` waits
    /// (tests bring their own clock).
    init(
        scope: AudioScope, defaults: UserDefaults = .standard,
        after: @escaping Scheduler = DevicePriorityModel.afterInRealTime,
        select: @escaping @MainActor (String) throws -> Void
    ) {
        self.scope = scope
        self.defaults = defaults
        self.after = after
        self.select = select
        func key(_ name: String) -> String { Self.key(name, of: scope) }
        // Saved only when the switch is used.
        let wasEverUsed = defaults.object(forKey: key("enabled")) != nil
        list = PriorityList(
            wasEverUsed ? StoredJSON.array(PriorityEntry.self, forKey: key("list"), in: defaults) : [])
        isEnabled = defaults.flag(forKey: key("enabled"), default: false)
    }

    /// The devices were read: notes what is connected and in use, makes room for new devices,
    /// and switches if something connected or disconnected. With `onlyToLook` it notes what is
    /// connected and in use, for the page in Settings, and nothing else.
    func devicesRead(_ devices: [AudioDevice], currentUID: String?, onlyToLook: Bool = false) {
        self.devices = devices
        self.currentUID = currentUID
        connected = Set(devices.map(\.uid))
        isOnlyLooking = onlyToLook
        guard !onlyToLook else { return }
        let before = known
        known = connected
        startListIfNeeded()
        guard !list.entries.isEmpty else { return }
        list.rename(from: devices)
        let new = devices.filter { !list.contains($0.uid) && !settling.contains($0.uid) }
        guard let before else {
            // Already there when Gauge started, so macOS has long made its choice.
            new.forEach(place)
            return
        }
        guard connected != before else { return }
        isPickedByHand = false
        new.forEach(settle)
        scheduleSwitch()
    }

    /// Makes the first list, once this is on and the devices are known.
    private func startListIfNeeded() {
        guard isEnabled, list.entries.isEmpty else { return }
        list = PriorityList(connected: devices, inUse: currentUID)
    }

    /// The user picked a device: it stays until the next one comes or goes, whatever else was
    /// about to happen.
    func pickedByHand() {
        isPickedByHand = true
    }

    /// Moves the device `uid` to `index`.
    func move(_ uid: String, to index: Int) {
        list.move(uid, to: index)
        isPickedByHand = false
        scheduleSwitch()
    }

    /// Forgets an unplugged device.
    func remove(_ uid: String) {
        guard !connected.contains(uid) else { return }
        list.remove(uid)
    }

    private func settle(_ device: AudioDevice) {
        settling.insert(device.uid)
        after(Self.settleDelay) { [weak self] in
            guard let self else { return }
            settling.remove(device.uid)
            guard connected.contains(device.uid) else { return }
            place(device)
            scheduleSwitch()
        }
    }

    private func place(_ device: AudioDevice) {
        list.add(device, macOSChose: currentUID == device.uid, connected: connected)
    }

    private func scheduleSwitch() {
        guard isEnabled, !switchPending else { return }
        switchPending = true
        after(Self.switchDelay) { [weak self] in
            self?.switchPending = false
            self?.applyChoice()
        }
    }

    private func applyChoice() {
        let isSettling = currentUID.map(settling.contains) ?? false
        guard isEnabled, !isOnlyLooking, !isSettling, !isPickedByHand, let choice = list.best(among: connected),
            choice != currentUID
        else { return }
        do {
            try select(choice)
        } catch {
            Self.logger.error("Couldn't switch to a preferred device: \(String(describing: error), privacy: .public)")
        }
    }

    private func save() {
        if let data = try? JSONEncoder().encode(list.entries) { defaults.set(data, forKey: key("list")) }
    }

    private func key(_ name: String) -> String { Self.key(name, of: scope) }

    private static func key(_ name: String, of scope: AudioScope) -> String {
        "sound.priority.\(scope == .output ? "output" : "input").\(name)"
    }
}
