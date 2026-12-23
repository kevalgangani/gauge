import CoreGraphics
import Foundation

/// One tap on macOS's stream of events, as ``EventWatcher`` needs it. Tests use a made-up one.
protocol EventTapping: AnyObject {
    /// Whether events come through. macOS can stop a tap by itself: one that was slow to answer, or
    /// any once the permission has gone.
    var isEnabled: Bool { get }
    /// Asks macOS to start or stop it. Whether it did is only told by ``isEnabled``.
    func setEnabled(_ isEnabled: Bool)
    /// What a run loop needs to answer the tap's events.
    func source() -> CFRunLoopSource?
    /// Takes it off macOS's list for good; one that is only stopped would stay there.
    func invalidate()
}

/// The real one.
final class EventTap: EventTapping {
    private let port: CFMachPort

    /// Registers a tap for `types`, stopped at first. `callback` gets `context` with each event.
    /// Nil when macOS doesn't allow it.
    init?(
        for types: [CGEventType], options: CGEventTapOptions, callback: @escaping CGEventTapCallBack,
        context: UnsafeMutableRawPointer
    ) {
        let mask = types.reduce(CGEventMask(0)) { $0 | 1 << $1.rawValue }
        guard
            let port = CGEvent.tapCreate(
                tap: .cgSessionEventTap, place: .headInsertEventTap, options: options, eventsOfInterest: mask,
                callback: callback, userInfo: context)
        else { return nil }
        self.port = port
        setEnabled(false)
    }

    var isEnabled: Bool { CFMachPortIsValid(port) && CGEvent.tapIsEnabled(tap: port) }

    func setEnabled(_ isEnabled: Bool) { CGEvent.tapEnable(tap: port, enable: isEnabled) }

    func source() -> CFRunLoopSource? { CFMachPortCreateRunLoopSource(nil, port, 0) }

    func invalidate() {
        setEnabled(false)
        CFMachPortInvalidate(port)
    }
}
