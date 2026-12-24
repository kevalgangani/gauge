import Foundation
import Testing

@testable import Gauge

/// Pins the Settings "Updates" section's behaviour against a fake updater.
@MainActor
struct UpdatesModelTests {
    private let fixedDate = Date(timeIntervalSince1970: 1_796_000_000)

    private func pair(canCheck: Bool = false, configured: Bool = true) -> (UpdatesModel, FakeUpdater) {
        let fake = FakeUpdater()
        fake.canCheckForUpdates = canCheck
        let model = UpdatesModel(
            updater: fake, isConfigured: configured, appVersion: "1.0", now: { [fixedDate] in fixedDate })
        return (model, fake)
    }

    private func model() -> UpdatesModel { pair().0 }

    @Test func toggleStartsOffBeforeConsent() {
        #expect(model().automaticallyChecks == false)
    }

    @Test func toggleWritesThrough() {
        let (model, fake) = pair()
        model.automaticallyChecks = true
        #expect(fake.automaticallyChecksForUpdates)
    }

    @Test func checkNowCallsUpdaterOnce() {
        let (model, fake) = pair(canCheck: true)
        model.checkNow()
        #expect(fake.checkCount == 1)
    }

    @Test func checkNowDisabledWhileChecking() {
        let (model, fake) = pair(canCheck: false)
        #expect(!model.canCheckNow)
        model.checkNow()
        #expect(fake.checkCount == 0)
    }

    @Test func unconfiguredDisablesEverything() {
        let (model, fake) = pair(canCheck: true, configured: false)
        #expect(!model.canCheckNow)
        model.checkNow()
        #expect(fake.checkCount == 0)
        #expect(model.title == "Updates aren't set up in this build.")
        #expect(model.detail == nil)
    }

    @Test func unconfiguredToggleDoesNotWriteConsent() {
        let (model, fake) = pair(configured: false)
        model.automaticallyChecks = true
        #expect(!fake.automaticallyChecksForUpdates)
    }

    @Test func aFinishedCheckSaysWhen() throws {
        let (model, fake) = pair()
        #expect(model.title == "Gauge 1.0")
        #expect(model.detail == "Never checked for updates")
        fake.lastUpdateCheckDate = fixedDate
        fake.state = .upToDate
        fake.onStateChange?()
        #expect(model.title == "Gauge is up to date")
        #expect(try #require(model.detail).hasPrefix("Last checked today at"))
    }

    @Test(arguments: [
        (UpdateState.checking, "Checking for updates", false),
        (.available(version: "2.0"), "Gauge 2.0 is available", true),
        (.downloading(version: "2.0"), "Downloading Gauge 2.0", true),
        (.readyToInstall(version: "2.0"), "Gauge 2.0 is ready to install", true),
        (.noUpdate(reason: nil), "No update found", false),
        (.noUpdate(reason: "Offline."), "The new version isn't for this Mac", false),
        (.checkFailed(reason: "Offline."), "Couldn't check for updates", false),
        (.updateFailed(reason: "Offline."), "Couldn't update Gauge", false),
    ])
    func everyStateHasItsWords(state: UpdateState, title: String, hasUpdate: Bool) {
        let (model, fake) = pair()
        fake.state = state
        fake.onStateChange?()
        #expect(model.title == title)
        #expect(model.hasUpdate == hasUpdate)
        let hasReason = title.hasPrefix("Couldn't") || title.hasPrefix("The new version")
        #expect(model.detail == (hasReason ? "Offline." : "Never checked for updates"))
    }

    @Test func stateChangeRefreshesCanCheckNow() {
        let (model, fake) = pair(canCheck: true)
        fake.canCheckForUpdates = false
        fake.onStateChange?()
        #expect(!model.canCheckNow)
    }
}
