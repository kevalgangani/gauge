import AppKit
import ApplicationServices
import CoreGraphics
import GaugeCore

/// Makes the volume keys move in quarter steps (64 to the full range instead of 16), the way
/// macOS does when Option and Shift are held with them. It needs Accessibility permission.
///
/// - Each Volume Up or Down press is passed on with Option and Shift added, so macOS draws its
///   own volume notice and plays its own feedback.
/// - A press with Option, Command or Control already held is left to macOS.
/// - Presses from volume wheels and knobs are evened out by ``VolumeKeyGate``.
/// - If macOS turns the event tap off (it does when a tap is slow), it is turned back on.
@MainActor
final class VolumeKeySteps {
    private static let logger = Log.logger(category: "sound")

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var gate = VolumeKeyGate()

    /// Whether the keys are being changed now.
    var isRunning: Bool { tap != nil }

    /// Whether Gauge may watch the keys; asks macOS to show the Accessibility prompt if
    /// `prompting` and it may not.
    static func isAllowed(prompting: Bool) -> Bool {
        let options = ["AXTrustedCheckOptionPrompt": prompting] as CFDictionary
        return AXIsProcessTrustedWithOptions(options)
    }

    /// Starts changing the keys; false if macOS refused the event tap (no permission).
    @discardableResult
    func start() -> Bool {
        guard tap == nil else { return true }
        let mask = CGEventMask(1 << Self.systemDefinedType)
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        guard
            let tap = CGEvent.tapCreate(
                tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap, eventsOfInterest: mask,
                callback: volumeKeyCallback, userInfo: refcon)
        else {
            Self.logger.error("Couldn't listen for volume keys")
            return false
        }
        let source = CFMachPortCreateRunLoopSource(nil, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        self.tap = tap
        self.source = source
        return true
    }

    /// Stops changing the keys.
    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        if let source { CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes) }
        // A tap that is only turned off stays registered with macOS.
        if let tap { CFMachPortInvalidate(tap) }
        tap = nil
        source = nil
    }

    /// The `NSEvent` type of media keys.
    static let systemDefinedType = 14

    /// What to do with a key event.
    enum Decision: Sendable {
        /// Leave it as it is.
        case pass
        /// Drop it (a wheel's stray press, or one too many).
        case drop
        /// Pass it on with Option and Shift added.
        case quarterStep
    }

    fileprivate func decide(_ type: CGEventType, key: VolumeKey?, flags: CGEventFlags) -> Decision {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return .pass
        }
        guard let key else { return .pass }
        let held: CGEventFlags = [.maskAlternate, .maskCommand, .maskControl]
        guard flags.isDisjoint(with: held) else { return .pass }
        guard key.isDown else {
            gate.released()
            return .quarterStep
        }
        return gate.accepts(raising: key.isUp, at: ProcessInfo.processInfo.systemUptime) ? .quarterStep : .drop
    }
}

/// A Volume Up or Down key event, read from a media-key event.
struct VolumeKey: Sendable {
    /// Whether it is Volume Up (else Down).
    let isUp: Bool
    /// Whether it is the press (else the release).
    let isDown: Bool

    /// The media-key codes for Volume Up and Down.
    static let upCode = 0
    static let downCode = 1

    init?(_ event: CGEvent) {
        guard let event = NSEvent(cgEvent: event), event.type == .systemDefined, event.subtype.rawValue == 8 else {
            return nil
        }
        self.init(data: event.data1)
    }

    /// Reads `data` (an event's `data1`): the key in its high half, its state in the low one.
    init?(data: Int) {
        let code = (data & 0xFFFF_0000) >> 16
        guard code == Self.upCode || code == Self.downCode else { return nil }
        isUp = code == Self.upCode
        isDown = (data & 0xFF00) >> 8 == 0xA
    }
}

private func volumeKeyCallback(
    proxy: CGEventTapProxy, type: CGEventType, event: CGEvent, refcon: UnsafeMutableRawPointer?
) -> Unmanaged<CGEvent>? {
    guard let refcon else { return Unmanaged.passUnretained(event) }
    let steps = Unmanaged<VolumeKeySteps>.fromOpaque(refcon).takeUnretainedValue()
    let key = VolumeKey(event)
    let flags = event.flags
    let decision = MainActor.assumeIsolated { steps.decide(type, key: key, flags: flags) }
    switch decision {
    case .pass: return Unmanaged.passUnretained(event)
    case .drop: return nil
    case .quarterStep:
        event.flags = flags.union([.maskAlternate, .maskShift])
        return Unmanaged.passUnretained(event)
    }
}
