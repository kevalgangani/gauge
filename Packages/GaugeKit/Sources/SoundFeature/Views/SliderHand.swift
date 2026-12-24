import Foundation

/// A volume as a slider needs it: read and set at any moment, not as it was when the view was drawn. The
/// volume keys, another app and another output change it at any time, and a step from an old value is a
/// jump.
@MainActor
struct SoundLevel {
    /// The device or the app it belongs to now; nil for none.
    let id: () -> String?
    /// The volume as last read, 1 being 100%.
    let volume: () -> Double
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
/// - one that is louder, but not louder than what was asked for before, comes late from there. The hand
///   has turned it down since, so it keeps its place too;
/// - any other is a change from elsewhere, or a late answer on the way up. The way so far is forgotten.
///
/// In doubt the quieter one counts. A slow device may fall short that way. It never goes too far, which
/// could hurt somebody's ears.
@MainActor
final class SliderHand {
    /// How far an answer can be from what was asked for and still be that, rounded. A device with only ten
    /// steps is half a step off at most, 0.05. A press of a volume key is more, a sixteenth.
    static let rounding = 0.055
    /// After this many seconds without a move the device has said what it has to say.
    static let rest = 1.0
    /// How near 100% a slider that goes past it stays there.
    static let hold = 0.04

    /// `volume`, or 100% when it is near, so it's easy to land exactly there.
    static func held(_ volume: Double) -> Double { abs(volume - 1) < hold ? 1 : volume }

    private var id: String?
    private var start = 0.0
    /// How far the hand went from `start`.
    private var way = 0.0
    private var lastAsked: Double?
    /// The loudest it asked for since it began. An answer up to there can be a late one.
    private var loudest = 0.0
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

    /// Moves `level` by `distance`, and returns what it asked for; nil when there is nothing to move.
    @discardableResult
    func move(_ level: SoundLevel, by distance: Double, upTo maximum: Double) -> Double? {
        level.refresh()
        guard let id = level.id() else { return nil }
        let volume = level.volume()
        follow(id, volume)
        return ask(level, for: start + way + distance, now: volume, upTo: maximum)
    }

    /// The device said something new while the hand rests. Unnoticed, a volume that goes away and comes back
    /// to where the hand began would look like a device that hasn't answered yet.
    func notice(_ level: SoundLevel) {
        guard let id = level.id(), id == self.id else { return }
        follow(id, level.volume(), isMove: false)
    }

    /// The slider asks for `value` without a drag, as an app that controls this one may. That is a step
    /// towards it: what the slider counted from may be long gone.
    func step(_ level: SoundLevel, towards value: Double, upTo maximum: Double) {
        level.refresh()
        let step = maximum / 10
        move(level, by: min(max(value - level.volume(), -step), step), upTo: maximum)
    }

    /// Takes in what the device says now.
    private func follow(_ id: String, _ volume: Double, isMove: Bool = true) {
        let now = ProcessInfo.processInfo.systemUptime
        defer { if isMove { lastMove = now } }
        if id != self.id || now - lastMove > Self.rest {
            self.id = id
            (start, way, loudest, lastAsked) = (volume, 0, volume, nil)
        } else if volume != start {
            let missing = start + way - volume
            let isLate = missing < 0 && volume <= loudest + Self.rounding
            if isLate || abs(missing) <= Self.rounding {
                (start, way) = (volume, missing)
            } else {
                (start, way, loudest, lastAsked) = (volume, 0, max(loudest, volume), nil)
            }
        }
    }

    private func ask(_ level: SoundLevel, for wanted: Double, now volume: Double, upTo maximum: Double) -> Double {
        let wanted = min(max(wanted, 0), maximum)
        way = wanted - start
        let asked = maximum > 1 ? Self.held(wanted) : wanted
        // Said again only while it isn't so.
        if asked != volume || asked != lastAsked { level.set(asked) }
        lastAsked = asked
        loudest = max(loudest, asked)
        return asked
    }

    // MARK: A drag

    func beginDrag(_ level: SoundLevel) {
        level.refresh()
        drag = level.id().map { .held(id: $0, pointer: nil) } ?? .lost
    }

    func endDrag() { drag = nil }

    /// The slider went away under the hand: the rest of the drag is for nothing.
    func loseDrag() { if isDragging { drag = .lost } }

    /// The pointer is at `value` of the slider; returns where the knob is then, nil for where the volume is.
    func dragged(_ level: SoundLevel, to value: Double, upTo maximum: Double) -> Double? {
        guard case .held(let id, let pointer) = drag else { return nil }
        guard let pointer else {
            // It went down there, on the knob or on the track: that is what the hand asks for.
            follow(id, level.volume())
            drag = .held(id: id, pointer: value)
            return ask(level, for: value, now: level.volume(), upTo: maximum)
        }
        level.refresh()
        guard level.id() == id else {
            drag = .lost
            return nil
        }
        drag = .held(id: id, pointer: value)
        return move(level, by: value - pointer, upTo: maximum)
    }
}
