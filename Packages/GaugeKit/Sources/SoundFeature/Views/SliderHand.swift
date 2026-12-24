import Foundation

/// A volume as a slider needs it: read and set at any moment, not as it was when the view was drawn. The
/// volume keys, another app and another output change it at any time, and a step from an old value is a
/// jump.
@MainActor
struct SoundLevel {
    /// The device or the app it belongs to now; nil for none.
    let id: () -> String?
    /// The volume as last read, 1 being 100%; nil while the device can't say it.
    let volume: () -> Double?
    /// Reads it again, for a change that wasn't reported yet.
    var refresh: () -> Void = {}
    let set: (Double) -> Void
}

/// The hand on a slider: turns what it does into volumes, by the wheel, a swipe, a key, VoiceOver or a
/// drag.
///
/// **A volume never moves further than the hand does.** It starts from what the device says and adds the
/// way the hand went since. While a device doesn't answer, because it is slow or rounds a small step away,
/// the way adds up. As soon as it says something else, that is the new start:
/// - an answer near what was asked for is the same volume, rounded, so the hand keeps its place;
/// - one that is louder can come late: it is on the way down to what was asked for, or was asked for
///   itself and not answered yet. The hand has turned it down since, so it keeps its place too;
/// - any other is a change from elsewhere, or a late answer on the way up. The way so far is forgotten.
///
/// After a ``rest`` the device has answered, if it ever does, and the hand begins anew at what it says. With
/// one exception: while that is still the old, louder volume, the hand goes on from where it had turned it
/// down to. So a move down never asks for more than the last one did, and a move up for one step more at
/// most, unless something else changed the volume.
///
/// In doubt the quieter one counts. A slow device may fall short that way. It never goes too far, which
/// could hurt somebody's ears.
@MainActor
final class SliderHand {
    /// How far an answer can be from what was asked for and still be that, rounded. A device with only ten
    /// steps is half a step off at most, 0.05. A press of a volume key is more, a sixteenth.
    static let rounding = 0.055
    /// How many seconds without a move are a rest.
    static let rest = 1.0
    /// What a device hasn't answered after this many seconds, it never will.
    static let patience = 10.0
    /// The time in seconds. Tests have one of their own, so that a rest takes none.
    static var clock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    /// How near 100% a slider that goes past it stays there.
    static let hold = 0.04

    /// `volume`, or 100% when it is near, so it's easy to land exactly there.
    static func held(_ volume: Double) -> Double { abs(volume - 1) < hold ? 1 : volume }

    private var id: String?
    private var start = 0.0
    /// How far the hand went from `start`.
    private var way = 0.0
    private var lastAsked: Double?
    /// What it asked for and the device hasn't answered yet, the oldest first.
    private var pending: [Double] = []
    private var lastMove = -Double.infinity

    private enum Drag {
        /// The knob is held, on the volume of `id`; `pointer` is where it was last.
        case held(id: String, pointer: Double?)
        /// The volume went to another device or app under the drag, or the slider went away. It is over then.
        case lost
    }

    private var drag: Drag?
    var isDragging: Bool { drag != nil }

    // MARK: Steps

    /// Whose volume `level` is now, and how loud; nil when there is none. One that is missing for a moment,
    /// as while headphones connect again, isn't 0: the hand has lost it, and begins anew with the next.
    private func reading(_ level: SoundLevel) -> (id: String, volume: Double)? {
        guard let id = level.id(), let volume = level.volume() else {
            id = nil
            return nil
        }
        return (id, volume)
    }

    /// Moves `level` by `distance`, and returns what it asked for; nil when there is nothing to move.
    @discardableResult
    func move(_ level: SoundLevel, by distance: Double, upTo maximum: Double) -> Double? {
        level.refresh()
        guard let now = reading(level) else { return nil }
        follow(now.id, now.volume)
        return ask(level, for: start + way + distance, now: now.volume, upTo: maximum)
    }

    /// The device said something new while the hand rests. Unnoticed, a volume that goes away and comes back
    /// to where the hand began would look like a device that hasn't answered yet.
    func notice(_ level: SoundLevel) {
        guard let now = reading(level), now.id == id else { return }
        follow(now.id, now.volume, isMove: false)
    }

    /// The slider asks for `value` without a drag, as an app that controls this one may. That is a step
    /// towards it: what the slider counted from may be long gone.
    func step(_ level: SoundLevel, towards value: Double, upTo maximum: Double) {
        level.refresh()
        guard let volume = level.volume() else { return }
        let step = maximum / 10
        move(level, by: min(max(value - volume, -step), step), upTo: maximum)
    }

    private static func isNear(_ one: Double, _ other: Double) -> Bool { abs(one - other) <= rounding }

    private func begin(_ id: String, _ volume: Double) {
        self.id = id
        (start, way, lastAsked, pending) = (volume, 0, nil, [])
    }

    /// Takes in what the device says now.
    private func follow(_ id: String, _ volume: Double, isMove: Bool = true) {
        let now = Self.clock()
        let pause = now - lastMove
        defer { if isMove { lastMove = now } }
        guard id == self.id else {
            self.id = id
            (start, way, lastAsked, pending) = (volume, 0, nil, [])
            return
        }
        if pause > Self.patience { pending.removeAll { !Self.isNear($0, start + way) } }
        if volume != start { hear(volume) }
        // What it ignored on the way up mustn't come all at once when it listens again.
        if pause > Self.rest { way = pending.isEmpty ? 0 : min(way, 0) }
    }

    /// The device says something new.
    private func hear(_ volume: Double) {
        let missing = start + way - volume
        let isLate = volume < start || pending.contains { volume <= $0 + Self.rounding }
        if missing < 0 ? isLate : Self.isNear(missing, 0) && !pending.isEmpty {
            (start, way) = (volume, missing)
            // Those before it won't come any more.
            if let answered = pending.firstIndex(where: { abs($0 - volume) < 0.001 }) {
                pending.removeFirst(answered + 1)
            } else {
                pending.removeFirst(pending.firstIndex { Self.isNear($0, volume) } ?? 0)
            }
        } else {
            (start, way, lastAsked) = (volume, 0, nil)
        }
    }

    private func ask(_ level: SoundLevel, for wanted: Double, now volume: Double, upTo maximum: Double) -> Double {
        let wanted = min(max(wanted, 0), maximum)
        way = wanted - start
        let asked = maximum > 1 ? Self.held(wanted) : wanted
        // Said again only while it isn't so.
        if asked != volume || asked != lastAsked { level.set(asked) }
        lastAsked = asked
        pending.append(asked)
        return asked
    }

    // MARK: A drag

    func beginDrag(_ level: SoundLevel) {
        level.refresh()
        drag = reading(level).map { .held(id: $0.id, pointer: nil) } ?? .lost
    }

    func endDrag() { drag = nil }

    /// The slider went away under the hand: the rest of the drag is for nothing.
    func loseDrag() { if isDragging { drag = .lost } }

    /// The pointer is at `value` of the slider; returns where the knob is then, nil for where the volume is.
    func dragged(_ level: SoundLevel, to value: Double, upTo maximum: Double) -> Double? {
        guard case .held(let id, let pointer) = drag else { return nil }
        level.refresh()
        guard let now = reading(level), now.id == id else {
            drag = .lost
            return nil
        }
        drag = .held(id: id, pointer: value)
        if let pointer { return move(level, by: value - pointer, upTo: maximum) }
        // It went down there, on the knob or on the track: that is what the hand asks for.
        follow(id, now.volume)
        return ask(level, for: value, now: now.volume, upTo: maximum)
    }
}
