import Foundation
import IOKit.pwr_mgt
import Testing

@testable import SystemKit

/// Takes real assertions, each for a moment, and asks macOS what this process holds. Not tagged
/// `.hardware`: power management answers on VMs too.
@Suite struct PowerAssertionTests {
    /// The types of the assertions called `name` that macOS lists for this process.
    private func heldTypes(named name: String) throws -> [String] {
        var list: Unmanaged<CFDictionary>?
        #expect(IOPMCopyAssertionsByProcess(&list) == kIOReturnSuccess)
        let processes = try #require(list?.takeRetainedValue() as? [Int: [[String: Any]]])
        return (processes[Int(getpid())] ?? [])
            .filter { $0[kIOPMAssertionNameKey] as? String == name }
            .compactMap { $0[kIOPMAssertionTypeKey] as? String }
    }

    @Test(arguments: [
        (PowerAssertionKind.system, "PreventUserIdleSystemSleep"),
        (PowerAssertionKind.display, "PreventUserIdleDisplaySleep"),
    ])
    func isHeldUntilReleasedAndThenGone(kind: PowerAssertionKind, type: String) throws {
        let name = "Gauge test \(UUID().uuidString)"
        #expect(try heldTypes(named: name).isEmpty)

        let assertion = try PowerAssertion(kind, name: name)
        #expect(try heldTypes(named: name) == [type])

        try assertion.release()
        #expect(try heldTypes(named: name).isEmpty)
        // Releasing again is harmless.
        try assertion.release()
    }

    @Test func isGoneWhenItsOwnerIs() throws {
        let name = "Gauge test \(UUID().uuidString)"
        var assertion: PowerAssertion? = try PowerAssertion(.system, name: name)
        #expect(try heldTypes(named: name).count == 1)
        withExtendedLifetime(assertion) {}
        assertion = nil
        #expect(try heldTypes(named: name).isEmpty)
    }

    /// Watching starts and stops without a change to report.
    @Test @MainActor func watchesThePowerSources() throws {
        let watcher = try #require(PowerSourceWatcher {})
        watcher.cancel()
        watcher.cancel()
    }
}
