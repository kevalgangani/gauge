import Foundation

/// A scroll event, whatever made it.
struct ScrollEvent: Equatable, Sendable {
    enum Phase: Equatable, Sendable {
        /// Not part of a gesture with a beginning and an end.
        case none
        case began, moved, ended
    }

    /// How far to scroll, positive towards the start.
    var horizontal: Double = 0
    var vertical: Double = 0
    /// Whether it comes from a trackpad or a smooth mouse rather than a wheel with notches.
    var isContinuous = true
    var phase = Phase.none
    /// Whether the fingers have left and it only rolls on. Ended when this is the last such event.
    var momentum = Phase.none
    /// In seconds, from any start.
    var time: Double = 0

    /// How far it goes along its main axis, positive towards the end of a list.
    var forward: Double { -(abs(horizontal) > abs(vertical) ? horizontal : vertical) }
}

/// Turns scrolling into steps of the mark: one for a wheel's notch, and one for each deliberate
/// movement on a trackpad, however far it goes.
struct ScrollStepper: Equatable, Sendable {
    /// How far fingers have to move, in points, to mean it. A finger that only rests drifts by a
    /// few points, and a short flick covers several times this.
    static let deliberate = 18.0
    /// How long fingers rest between two movements. Events come every 8 to 16 ms while they move.
    static let rest = 0.12

    /// How far the present movement has gone since it last made a step or turned round.
    private var travelled = 0.0
    /// Which way the present movement has made its step; zero before it has.
    private var stepped = 0.0
    private var lastTime = -Double.infinity

    /// The step `event` makes: 1 for the next entry, -1 for the previous, 0 for none.
    mutating func step(for event: ScrollEvent) -> Int {
        guard event.momentum == .none else { return 0 }
        let distance = event.forward
        guard event.isContinuous else { return distance == 0 ? 0 : (distance > 0 ? 1 : -1) }
        if event.phase == .began || event.time - lastTime > Self.rest {
            travelled = 0
            stepped = 0
        }
        guard distance != 0 else { return 0 }
        lastTime = event.time
        // Only what goes one way adds up.
        travelled = travelled * distance < 0 ? distance : travelled + distance
        let direction = travelled > 0 ? 1.0 : -1.0
        guard abs(travelled) >= Self.deliberate, direction != stepped else { return 0 }
        stepped = direction
        travelled = 0
        return Int(direction)
    }
}
