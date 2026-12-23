import Foundation
import Testing

@testable import Gauge

/// Pins what About says about updates while Sparkle goes through a check and an update.
@Suite struct UpdateStateTests {
    /// Where `events` lead from the start.
    private func state(after events: UpdateState.Event...) -> UpdateState {
        events.reduce(into: .unknown) { $0.follow($1) }
    }

    @Test func aCheckEndsWithWhatItFound() {
        #expect(state(after: .checkStarted) == .checking)
        #expect(state(after: .checkStarted, .foundNothing, .ended(.done)) == .upToDate)
        #expect(state(after: .checkStarted, .found(version: "2.0"), .ended(.done)) == .available(version: "2.0"))
        #expect(state(after: .checkStarted, .ended(.failed(reason: "Offline"))) == .checkFailed(reason: "Offline"))
    }

    /// Nothing is known then, not even that Gauge is up to date.
    @Test func aCheckCalledOffLeavesNothing() {
        #expect(state(after: .checkStarted, .ended(.cancelled)) == .unknown)
        #expect(state(after: .checkStarted, .ended(.done)) == .unknown)
    }

    @Test func anUpdateIsDownloadedAndThenReady() {
        let found: [UpdateState.Event] = [.checkStarted, .found(version: "2.0"), .downloadStarted(version: "2.0")]
        var state = found.reduce(into: UpdateState.unknown) { $0.follow($1) }
        #expect(state == .downloading(version: "2.0"))
        state.follow(.downloaded(version: "2.0"))
        #expect(state == .readyToInstall(version: "2.0"))
        // "Install on quit".
        state.follow(.ended(.done))
        #expect(state == .readyToInstall(version: "2.0"))
    }

    @Test func aDownloadCalledOffLeavesTheUpdateAvailable() {
        let start: [UpdateState.Event] = [.found(version: "2.0"), .downloadStarted(version: "2.0")]
        for end in [UpdateState.Event.downloadCancelled, .ended(.cancelled)] {
            #expect((start + [end]).reduce(into: UpdateState.unknown) { $0.follow($1) } == .available(version: "2.0"))
        }
    }

    @Test func aFailureAfterTheCheckIsOneOfTheUpdate() {
        #expect(
            state(after: .found(version: "2.0"), .downloadStarted(version: "2.0"), .ended(.failed(reason: "Disk full")))
                == .updateFailed(reason: "Disk full"))
    }

    /// Sparkle ends a check that found nothing, and one that was called off, with an "error" too.
    @Test func notEveryErrorOfSparklesIsAFailure() {
        let error = { (code: Int) in
            NSError(domain: "SUSparkleErrorDomain", code: code, userInfo: [NSLocalizedDescriptionKey: "Text"])
        }
        #expect(SparkleUpdater.end(of: nil) == .done)
        #expect(SparkleUpdater.end(of: error(1001)) == .done)
        #expect(SparkleUpdater.end(of: error(4007)) == .cancelled)
        #expect(SparkleUpdater.end(of: error(4008)) == .cancelled)
        #expect(SparkleUpdater.end(of: error(2001)) == .failed(reason: "Text"))
        #expect(SparkleUpdater.end(of: NSError(domain: NSURLErrorDomain, code: 1001)) != .done)
    }

    /// Sparkle asks whether a method is there, so one with a name it doesn't know is never called.
    @Test(arguments: [
        "updater:mayPerformUpdateCheck:error:", "updater:didFindValidUpdate:", "updaterDidNotFindUpdate:error:",
        "updater:willDownloadUpdate:withRequest:", "updater:didDownloadUpdate:", "userDidCancelDownload:",
        "updater:didFinishUpdateCycleForUpdateCheck:error:",
    ])
    func sparkleFindsEveryMethodItReportsTo(name: String) {
        #expect(SparkleUpdater.instancesRespond(to: NSSelectorFromString(name)))
    }
}
