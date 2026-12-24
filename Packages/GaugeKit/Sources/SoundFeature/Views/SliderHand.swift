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

/// The hand on a slider: turns what it does into volumes.
///
/// **During a drag the volume is where the knob is held,** as in macOS's own sliders, whatever the device says
/// and whoever else turns it.
///
/// The wheel, a swipe, a key and VoiceOver go on from where the volume is, and that is what the device says.
/// It may say it late, rounded, once more or never. **There, in doubt the quieter counts: a volume louder
/// than where the hand is belongs to somebody else only when it can't be one that the hand asked for or began
/// with, said late or once more.**
///
/// So a volume never moves further than the hand does, which could hurt somebody's ears. A move down never
/// asks for more than the last one did, and a move up for one step more at most, unless something else
/// changed the volume. The hand has a place, and each thing the device says is one of these:
/// - **What was asked for last,** or near that, as devices round: the hand is where it was when it asked. If
///   it went on from the rounded volume, small steps would never add up. Once the device has said just what
///   it was asked for, a small change is a change, unless it only says something once more.
/// - **Louder,** and it can be the hand's own: the hand keeps its place, which is quieter. That is so for the
///   way down there, for what it asked for in the last ``patience`` seconds and hasn't heard, and for what
///   it heard in the last ``rest``.
/// - **Louder,** and it can't: somebody else's, and the hand goes on from there.
/// - **Quieter:** the hand goes on from there. It is somebody else's, or a late answer on the way up. So a
///   device that is late by more than about 60 ms may fall short on a fast swipe up, and on a slow one too if
///   it is 200 ms late or repeats after 300 ms. A drag gets there on all of them. Accepted until somebody has
///   tried it with real headphones.
///
/// While the device says nothing new, the way of the hand adds up. After a ``rest`` a way up that was
/// ignored is forgotten, or it would come all at once when the device listens again. A way down is kept,
/// since what the device still says is louder.
@MainActor
final class SliderHand {
    /// How far an answer can be from what was asked for and still be that, rounded. A device with only ten
    /// steps is half a step off at most, 0.05. A press of a volume key is more, a sixteenth.
    static let rounding = 0.055
    /// How many seconds without a move are a rest. A device says nothing once more after that long.
    static let rest = 1.0
    /// What a device hasn't answered after this many seconds without a move, it never will.
    static let patience = 10.0
    /// The time in seconds. Tests have one of their own, so that a rest takes none.
    static var clock: () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }
    /// How near 100% a slider that goes past it stays there.
    static let hold = 0.04

    /// `volume`, or 100% when it is near, so it's easy to land exactly there.
    static func held(_ volume: Double) -> Double { abs(volume - 1) < hold ? 1 : volume }

    private var id: String?
    /// What the device said last.
    private var start = 0.0
    /// How far the hand is from `start`: its place is the sum of the two.
    private var way = 0.0
    private var lastMove = -Double.infinity
    /// When it knew last what the device says.
    private var lastLook = -Double.infinity

    /// What it asked for last, and its place then: near 100% it asks for that.
    private var last: (asked: Double, place: Double)?

    /// What it asked for and the device may still say, the oldest first.
    private var asked: [Double] = []
    /// What the device said, or still said, in the last ``rest``: it may say that once more.
    private var heard: [(volume: Double, time: TimeInterval)] = []
    /// All that can be the hand's own.
    private var own: [Double] { asked + heard.map(\.volume) }

    private enum Drag {
        /// The knob is held, on the volume of `id`.
        case held(id: String)
        /// The volume went to another device or app under the drag, or the slider went away. It is over then.
        case lost
    }

    private var drag: Drag?
    var isDragging: Bool { drag != nil }

    // MARK: What the device says

    private static func isSame(_ one: Double, _ other: Double) -> Bool { abs(one - other) < 0.001 }
    private static func isNear(_ one: Double, _ other: Double) -> Bool { abs(one - other) <= rounding }

    /// Whether the device said just what it was asked for last, or wasn't asked for anything.
    private var hasAnswered: Bool { last.map { Self.isSame($0.asked, start) } ?? true }

    /// Whose volume `level` is now, and how loud. Nil when there is none, and also while it is missing for a
    /// moment, as when headphones connect again: that isn't 0. The hand keeps its place meanwhile.
    private func reading(_ level: SoundLevel) -> (id: String, volume: Double)? {
        guard let id = level.id(), let volume = level.volume() else { return nil }
        return (id, volume)
    }

    /// The device said something new while the hand rests. Unnoticed, a volume that goes away and comes back
    /// to where the hand began would look like a device that hasn't answered yet.
    func notice(_ level: SoundLevel) {
        guard let now = reading(level), now.id == id else { return }
        follow(now.id, now.volume, isMove: false)
    }

    /// Takes in what the device says now.
    private func follow(_ id: String, _ volume: Double, isMove: Bool = true) {
        let now = Self.clock()
        let pause = now - lastMove
        defer {
            lastLook = now
            if isMove { lastMove = now }
        }
        guard id == self.id else {
            self.id = id
            (start, way, last, asked, heard) = (volume, 0, nil, [], [(volume, now)])
            return
        }
        // What is new was said just now when the slider heard of it. A move may find it long after.
        let earliest = isMove && pause <= Self.patience ? lastLook : now
        heard.removeAll { earliest - $0.time > Self.rest }
        if pause > Self.patience { asked = [] }
        if volume != start { hear(volume, now) }
        // Also what it said long ago: that can be said once more as soon as the hand moves on.
        heard.removeAll { $0.volume == volume }
        heard.append((volume, now))
        if pause > Self.rest { way = hasAnswered ? 0 : min(way, 0) }
    }

    /// The device says something new.
    private func hear(_ volume: Double, _ now: TimeInterval) {
        let missing = start + way - volume
        let isSaidAgain = heard.contains { Self.isSame($0.volume, volume) }
        if let last, !hasAnswered || isSaidAgain, Self.isNear(last.asked, volume) {
            way = last.place - volume
        } else if missing < 0, volume < start || own.contains(where: { volume <= $0 + Self.rounding }) {
            way = missing
        } else {
            way = 0
            // Somebody else's: nothing was asked for since.
            if !own.contains(where: { Self.isNear($0, volume) }) { last = nil }
        }
        start = volume
        // The device answers in order, so what it was asked for before this it said unheard, or never will.
        // Unless it only says this once more.
        if !isSaidAgain {
            let count = asked.firstIndex { Self.isSame($0, volume) }.map { $0 + 1 }
            let done = asked.prefix(count ?? asked.firstIndex { Self.isNear($0, volume) } ?? 0)
            heard += done.map { ($0, now) }
            asked.removeFirst(done.count)
        }
    }

    // MARK: Steps

    /// Moves `level` by `distance`, and returns what it asked for; nil when there is nothing to move.
    @discardableResult
    func move(_ level: SoundLevel, by distance: Double, upTo maximum: Double) -> Double? {
        level.refresh()
        guard let now = reading(level) else { return nil }
        follow(now.id, now.volume)
        return ask(level, for: start + way + distance, upTo: maximum)
    }

    /// The slider asks for `value` without a drag, as an app that controls this one may. That is a step
    /// towards it: what the slider counted from may be long gone.
    func step(_ level: SoundLevel, towards value: Double, upTo maximum: Double) {
        level.refresh()
        guard let now = reading(level) else { return }
        follow(now.id, now.volume)
        let (place, step) = (start + way, maximum / 10)
        ask(level, for: place + min(max(value - place, -step), step), upTo: maximum)
    }

    @discardableResult
    private func ask(_ level: SoundLevel, for wanted: Double, upTo maximum: Double) -> Double {
        let place = min(max(wanted, 0), maximum)
        let asked = maximum > 1 ? Self.held(place) : place
        let isSaidAlready = asked == start && asked == last?.asked
        (way, last) = (place - start, (asked, place))
        // Said again only while it isn't so. The device may answer at once, so everything is noted before.
        if !isSaidAlready {
            self.asked.append(asked)
            level.set(asked)
        }
        return asked
    }

    // MARK: A drag

    func beginDrag(_ level: SoundLevel) {
        level.refresh()
        drag = reading(level).map { .held(id: $0.id) } ?? .lost
    }

    func endDrag() { drag = nil }

    /// The slider went away under the hand: the rest of the drag is for nothing.
    func loseDrag() { if isDragging { drag = .lost } }

    /// The pointer holds the knob at `value`, and so that is the volume, as in macOS's own sliders: whatever
    /// the device says, and whoever else turns it. Returns where the knob is, nil for where the volume is.
    func dragged(_ level: SoundLevel, to value: Double, upTo maximum: Double) -> Double? {
        guard case .held(let id) = drag else { return nil }
        level.refresh()
        guard let now = reading(level), now.id == id else {
            drag = .lost
            return nil
        }
        // For a step that comes after the drag.
        follow(id, now.volume)
        return ask(level, for: value, upTo: maximum)
    }
}
