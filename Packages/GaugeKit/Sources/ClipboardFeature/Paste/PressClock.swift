import Foundation

/// How long what the user asked for has waited since the press, or since it put something on the clipboard last. For a
/// press in line that is since its turn came. An app that copies all the time would keep it waiting without end
/// otherwise.
///
/// Only the searches for files and the waits for copies count, and not the time in which the user holds the keys or
/// something else is being pasted.
@MainActor
final class PressClock {
    /// How long it waits for copies that Gauge would replace, all together.
    static let copyTime: Duration = .milliseconds(500)

    /// The time in which the user gets to know nothing. Waiting for an empty copy to be filled doesn't count: that can
    /// be one from a phone, and ``copyTime`` limits it.
    private var quiet: Duration = .zero
    private var copying: Duration = .zero
    /// Whether the last copy couldn't be saved in that time. Nothing may be written then: it would be lost.
    private(set) var isGivenUp = false

    /// How long it still waits for copies.
    var timeForCopies: Duration { max(Self.copyTime - copying, .zero) }

    /// Whether the user is to be told that it takes a while, `time` after a search began.
    func isLate(after time: Duration = .zero) -> Bool { quiet + time >= FileLookup.quietTime }

    func addSearch(_ time: Duration) { quiet += time }

    /// Notes a wait for copies, `empty` of it for one without content.
    func addCopies(_ time: Duration, empty: Duration) {
        // One that is old enough is read at once. It counts all the same, or there could be one after the other.
        copying += max(time, Recorder.delay)
        quiet += time - empty
    }

    func giveUp() { isGivenUp = true }

    /// Something was put on the clipboard. What comes next has its own time.
    func restart() { (quiet, copying) = (.zero, .zero) }
}
