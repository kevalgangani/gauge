import Foundation

@testable import Gauge

/// An updater that records what the model asks of it.
@MainActor
final class FakeUpdater: UpdaterControlling {
    var automaticallyChecksForUpdates = false
    var canCheckForUpdates = false
    var lastUpdateCheckDate: Date?
    var state = UpdateState.unknown
    var onStateChange: (@MainActor () -> Void)?
    private(set) var checkCount = 0

    func checkForUpdates() {
        checkCount += 1
    }
}
