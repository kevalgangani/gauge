import Foundation
import IOKit.pwr_mgt
import os

/// What a ``PowerAssertion`` stops from sleeping while nobody uses the Mac.
public enum PowerAssertionKind: Sendable, Equatable, CaseIterable {
    /// The Mac itself; its display still turns off as usual.
    case system
    /// The display, and with it the Mac.
    case display

    /// The public assertion type.
    var type: String {
        switch self {
        case .system: kIOPMAssertPreventUserIdleSystemSleep
        case .display: kIOPMAssertPreventUserIdleDisplaySleep
        }
    }
}

/// Asks macOS not to sleep for lack of activity, from creation until released.
///
/// It uses the public IOKit power management calls and needs no permission. The Mac still
/// sleeps when its lid is closed, from the Apple menu and when the battery runs out. macOS drops the
/// assertion by itself when the process ends, however it ends.
public final class PowerAssertion: Sendable {
    /// The assertion's number, until it is released.
    private let id: OSAllocatedUnfairLock<IOPMAssertionID?>

    /// Takes the assertion.
    ///
    /// - Parameters:
    ///   - kind: What to keep awake.
    ///   - name: Why, as `pmset -g assertions` lists it.
    /// - Throws: ``SystemKitError/kernel(operation:code:)`` when macOS refuses.
    public init(_ kind: PowerAssertionKind, name: String) throws {
        var id = IOPMAssertionID(kIOPMNullAssertionID)
        let status = IOPMAssertionCreateWithName(
            kind.type as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn), name as CFString, &id)
        guard status == kIOReturnSuccess else {
            throw SystemKitError.kernel(operation: "IOPMAssertionCreateWithName", code: status)
        }
        self.id = OSAllocatedUnfairLock(initialState: id)
    }

    /// Gives the assertion up, so the Mac sleeps as usual. Does nothing the second time.
    ///
    /// - Throws: ``SystemKitError/kernel(operation:code:)`` when macOS reports a failure.
    public func release() throws {
        let held = id.withLock { id -> IOPMAssertionID? in
            defer { id = nil }
            return id
        }
        guard let held else { return }
        let status = IOPMAssertionRelease(held)
        guard status == kIOReturnSuccess else {
            throw SystemKitError.kernel(operation: "IOPMAssertionRelease", code: status)
        }
    }

    deinit { try? release() }
}
