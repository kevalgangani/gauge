import Foundation

/// Tells which presses of Volume Up and Down to act on, so that a volume wheel or knob on a
/// keyboard is even and a person pressing the keys notices nothing.
///
/// - **Pace.** A wheel sends a press for every notch. Those that count are held to one every
///   ``pace`` on average, by the generic cell rate algorithm (ITU-T I.371): each press takes up
///   its share of time, and one that comes more than a share early is dropped. Unlike a shortest
///   gap between presses, that keeps the pace of a wheel turned slightly too fast instead of
///   halving it.
/// - **Strays.** A press the other way right after the last one, within ``turnaround``, is
///   dropped unless the next press goes that way too. So a wheel turned back loses one fine
///   step, and a lone stray changes nothing.
/// - **Holding a key.** macOS repeats the press without a release in between (`processKeyRepeats`
///   in Apple's IOHIDFamily), at the pace the user set. Those all count, and a press of the
///   other key after them is no stray, because wheels don't hold.
struct VolumeKeyGate {
    /// The time each press takes up: 30 ms, the fastest key repeat System Settings offers. So a
    /// wheel moves the volume no faster than holding a key can, half its range in a second.
    static let pace: TimeInterval = 0.03

    /// How soon after a press one the other way can't be meant. People tapping as fast as they
    /// can manage 4.8 to 5.7 taps a second (Frontiers in Neurology 2022, 965031), over 170 ms
    /// apart, without changing keys or direction.
    static let turnaround: TimeInterval = 0.15

    private struct Press {
        var isUp: Bool
        var time: TimeInterval
        /// Whether macOS repeated it for a key held down.
        var isRepeat = false
    }

    /// The last press, counted or not, and whether its key is still down.
    private var last: Press?
    private var isDown = false
    /// The way the volume is going.
    private var isGoingUp: Bool?
    /// Whether the last press went the other way and is waiting for a second.
    private var isDoubted = false
    /// When the presses that counted have taken up their time.
    private var nextDue = -TimeInterval.infinity

    /// Whether to act on a press of Volume Up (`raising`) or Down at `time`.
    mutating func accepts(raising: Bool, at time: TimeInterval) -> Bool {
        let previous = last
        let isRepeat = isDown && previous?.isUp == raising
        last = Press(isUp: raising, time: time, isRepeat: isRepeat)
        isDown = true
        if isRepeat, raising == isGoingUp { return true }
        if let previous, let isGoingUp, raising != isGoingUp, !isDoubted, !previous.isRepeat,
            time - previous.time < Self.turnaround
        {
            isDoubted = true
            return false
        }
        isDoubted = false
        isGoingUp = raising
        guard time >= nextDue - Self.pace else { return false }
        nextDue = max(nextDue, time) + Self.pace
        return true
    }

    /// The key was let go.
    mutating func released() {
        isDown = false
    }
}
