import SwiftUI
import SystemKit

/// A stand-in for the system in previews: nothing is kept awake and time stands still.
@MainActor
private final class PreviewSystem: SleepPreventing, KeepAwakePower, KeepAwakeClock {
    private struct Refused: Error {}
    private struct Nothing: SleepPrevention, KeepAwakeTask {
        func release() {}
        func cancel() {}
    }

    let now = ContinuousClock.now
    let date = Date()
    private let level: KeepAwakeBattery?
    private let refuses: Bool

    init(level: KeepAwakeBattery? = KeepAwakeBattery(percent: 80, isInUse: false), refuses: Bool = false) {
        self.level = level
        self.refuses = refuses
    }

    func prevent(_ kind: PowerAssertionKind) throws -> any SleepPrevention {
        if refuses { throw Refused() }
        return Nothing()
    }
    func battery() -> KeepAwakeBattery? { level }
    func onChange(_ action: @escaping @MainActor () -> Void) -> any KeepAwakeTask { Nothing() }
    func onWake(_ action: @escaping @MainActor () -> Void) -> any KeepAwakeTask { Nothing() }
    func schedule(at instant: ContinuousClock.Instant, _ action: @escaping @MainActor () -> Void) -> any KeepAwakeTask {
        Nothing()
    }
}

@MainActor
private func dropdown(_ system: PreviewSystem, turnedOn duration: KeepAwakeDuration? = nil) -> some View {
    let preferences = KeepAwakePreferences()
    let model = KeepAwakeModel(preferences: preferences, sleep: system, power: system, clock: system)
    model.start()
    if let duration { model.turnOn(duration) }
    return KeepAwakeDetailView(model: model, preferences: preferences)
}

#Preview("Off") { dropdown(PreviewSystem()) }
#Preview("For 2 hours") { dropdown(PreviewSystem(), turnedOn: .twoHours) }
#Preview("Until turned off, no battery") { dropdown(PreviewSystem(level: nil), turnedOn: .untilTurnedOff) }
#Preview("Battery too low") {
    dropdown(PreviewSystem(level: KeepAwakeBattery(percent: 9, isInUse: true)), turnedOn: .oneHour)
}
#Preview("Refused") { dropdown(PreviewSystem(refuses: true), turnedOn: .oneHour) }
