import GaugeCore
import SystemKit

/// The Mac's battery, as far as Keep Awake needs it.
struct KeepAwakeBattery: Equatable, Sendable {
    /// The charge in whole percent.
    let percent: Int
    /// Whether the Mac runs on the battery now.
    let isInUse: Bool

    init(percent: Int, isInUse: Bool) {
        self.percent = percent
        self.isInUse = isInUse
    }

    /// The battery in `status`; `nil` while its capacity is unknown.
    init?(_ status: PowerSourceStatus) {
        guard status.maxCapacity > 0 else { return nil }
        let charge = Double(status.currentCapacity) / Double(status.maxCapacity)
        self.init(percent: Int((charge * 100).rounded()), isInUse: !status.isOnACPower)
    }
}

/// The Mac's battery and changes to it. Tests use a fake.
@MainActor
protocol KeepAwakePower: AnyObject {
    /// The battery now; `nil` on a Mac without one.
    func battery() -> KeepAwakeBattery?
    /// Calls `action` when the Mac is plugged in or unplugged or the charge changes.
    func onChange(_ action: @escaping @MainActor () -> Void) -> any KeepAwakeTask
}

/// ``KeepAwakePower`` from macOS's power sources.
@MainActor
final class SystemKeepAwakePower: KeepAwakePower {
    private struct Observation: KeepAwakeTask {
        let watcher: PowerSourceWatcher?
        func cancel() { watcher?.cancel() }
    }

    func battery() -> KeepAwakeBattery? {
        PowerSources.internalBattery().flatMap(KeepAwakeBattery.init)
    }

    func onChange(_ action: @escaping @MainActor () -> Void) -> any KeepAwakeTask {
        let watcher = PowerSourceWatcher(onChange: action)
        if watcher == nil { Log.logger(category: "keepAwake").error("Couldn't watch the power source") }
        return Observation(watcher: watcher)
    }
}
