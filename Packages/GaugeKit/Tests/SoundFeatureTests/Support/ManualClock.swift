import Foundation

/// Runs a model's delayed actions when told how much time has passed.
@MainActor
final class ManualClock {
    private var waiting: [(due: TimeInterval, action: @MainActor () -> Void)] = []
    private(set) var now: TimeInterval = 0

    func after(_ delay: TimeInterval, _ action: @escaping @MainActor () -> Void) {
        waiting.append((now + delay, action))
    }

    func advance(_ time: TimeInterval) {
        let end = now + time
        while let next = waiting.indices.filter({ waiting[$0].due <= end }).min(by: {
            waiting[$0].due < waiting[$1].due
        }) {
            let (due, action) = waiting.remove(at: next)
            now = due
            action()
        }
        now = end
    }
}
