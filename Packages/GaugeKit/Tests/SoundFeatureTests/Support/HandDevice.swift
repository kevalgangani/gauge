import Foundation

/// How a made-up device does what it is told.
enum HandDevice: CaseIterable {
    case exact, tenSteps, sixteenSteps, twentySteps, oneLate, threeLate, tenLate, fading, never, forgetful, lazy
    case limited, floored
    /// It says each volume once more, 0.05 to 0.5 s later, whatever it has done since.
    case twice, twiceAndLate, twiceInTenSteps, twiceInSixteenSteps

    /// The size of its steps.
    var step: Double? {
        [
            .tenSteps: 0.1, .sixteenSteps: 0.0625, .twentySteps: 0.05, .twiceInTenSteps: 0.1,
            .twiceInSixteenSteps: 0.0625,
        ][self]
    }
    /// How many more it has to be told before it does one.
    var delay: Int? { [.oneLate: 1, .threeLate: 3, .tenLate: 10, .twiceAndLate: 3][self] }
    var isTwice: Bool { [.twice, .twiceAndLate, .twiceInTenSteps, .twiceInSixteenSteps].contains(self) }
}

/// A volume that answers in the way of its ``HandDevice``.
@MainActor
final class HandledDevice {
    let kind: HandDevice
    private(set) var volume: Double
    /// How long after that it says each volume once more, if always the same.
    var echo: Double?
    /// Called when it says something.
    var onSay: () -> Void = {}
    /// What it was told and hasn't done yet.
    private var waiting: [Double] = []
    /// What it will say once more, and when.
    private var repeats: [(time: Double, volume: Double)] = []
    private(set) var time = 0.0
    private var count = 0

    init(_ kind: HandDevice, at volume: Double) {
        (self.kind, self.volume) = (kind, volume)
    }

    private func say(_ volume: Double) {
        self.volume = volume
        if kind.isTwice {
            // In the order it said them first.
            let delay = echo ?? [0.05, 0.35, 0.5, 0.2][count % 4]
            repeats.append((max(time + delay, repeats.last?.time ?? 0), volume))
        }
        onSay()
    }

    /// Time goes by, and what it says once more comes in its turn.
    func pass(_ seconds: Double) {
        let end = time + seconds
        while let next = repeats.first, next.time <= end {
            repeats.removeFirst()
            (time, volume) = (next.time, next.volume)
            onSay()
        }
        time = end
    }

    /// It does `count` of what is on its way.
    func work(off count: Int) {
        for _ in 0..<count {
            guard let next = waiting.first else { return }
            // One that fades goes there little by little.
            say(kind == .fading ? volume + min(max(next - volume, -0.04), 0.04) : next)
            if volume == next { waiting.removeFirst() }
        }
    }

    private func rounded(_ value: Double) -> Double {
        kind.step.map { (value / $0).rounded() * $0 } ?? value
    }

    /// Somebody else turns it; false when that is where it is already.
    func turn(to volume: Double) -> Bool {
        guard rounded(volume) != self.volume else { return false }
        (waiting, repeats) = ([], [])
        say(rounded(volume))
        return true
    }

    func tell(_ value: Double) {
        count += 1
        if kind.step != nil {
            say(rounded(value))
        } else if let delay = kind.delay {
            waiting.append(value)
            if waiting.count > delay { work(off: 1) }
        } else {
            tellAnother(value)
        }
    }

    private func tellAnother(_ value: Double) {
        switch kind {
        case .fading: waiting = [value]
        // It misses two of three.
        case .forgetful: if count.isMultiple(of: 3) { say(value) }
        // It does the last of five only.
        case .lazy: if count.isMultiple(of: 5) { say(value) }
        case .limited: say(min(value, 0.6))
        case .floored: say(max(value, 0.2))
        case .never: break
        default: say(value)
        }
    }
}
