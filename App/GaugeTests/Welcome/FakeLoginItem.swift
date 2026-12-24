import Foundation

@testable import Gauge

/// A login item that records changes and can be made to fail.
@MainActor
final class FakeLoginItem: LoginItemControlling {
    struct Failure: LocalizedError {
        var errorDescription: String? { "Registration failed." }
    }

    var isEnabled = false
    var needsApproval = false
    var error: Failure?
    private(set) var changes: [Bool] = []
    private(set) var settingsOpened = 0

    func openSystemSettings() { settingsOpened += 1 }

    func setEnabled(_ isOn: Bool) throws {
        changes.append(isOn)
        if let error { throw error }
        isEnabled = isOn
    }
}
