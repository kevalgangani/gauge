import CoreAudio
import Foundation
import SystemKit
import Testing

@testable import SoundFeature

/// A route that can't be built, for example because its output isn't ready yet.
@MainActor
struct AppAudioRetryTests {
    private let system = FakeAppAudio()
    private let outputs = Outputs()
    private let defaults: UserDefaults
    private let spotify = "com.spotify.client"

    /// The outputs the model sees, to change during a test.
    private final class Outputs {
        var now = AppAudioOutputs(connected: ["speakers"], defaultUID: "speakers", defaultID: 100)
    }

    init() throws {
        defaults = try #require(UserDefaults(suiteName: "apps-retry-\(UUID().uuidString)"))
        system.add(1, app: spotify, name: "Spotify")
    }

    /// A model whose app has a volume set, and whose first attempt to route it was refused.
    private func modelWithAFailedRoute() -> AppAudioModel {
        let model = AppAudioModel(system: system, defaults: defaults) { [outputs] in outputs.now }
        system.refusesRoutes = true
        model.setVolume(0.5, app: spotify)
        return model
    }

    /// Long enough for the retry, had there been another.
    private func waitForRetry() async throws {
        try await Task.sleep(for: .seconds(AppAudioModel.retryDelay * 1.5))
    }

    @Test func aFailedRouteIsTriedOnceMoreByItself() async throws {
        let model = modelWithAFailedRoute()
        #expect(model.failedApps == ["Spotify"])
        system.refusesRoutes = false
        try await waitForRetry()
        #expect(system.live.count == 1)
        #expect(model.failedApps.isEmpty)
    }

    @Test func aRouteThatKeepsFailingIsNotTriedInALoop() async throws {
        let model = modelWithAFailedRoute()
        for _ in 0..<3 {
            try await waitForRetry()
            model.refresh()
        }
        #expect(system.attempts == 2)
        #expect(model.failedApps == ["Spotify"])
    }

    @Test func aChangeOfOutputsTriesFailedRoutesAgain() async throws {
        let model = modelWithAFailedRoute()
        try await waitForRetry()
        system.refusesRoutes = false
        model.refresh()
        #expect(system.live.isEmpty)
        outputs.now = AppAudioOutputs(connected: ["speakers", "airpods"], defaultUID: "airpods", defaultID: 101)
        model.refresh()
        #expect(system.live.map(\.outputUID) == ["airpods"])
        #expect(model.failedApps.isEmpty)
    }

    @Test func anOutputNotReadyWhenItAppearsGetsItsOwnRetry() async throws {
        let model = modelWithAFailedRoute()
        try await waitForRetry()
        outputs.now = AppAudioOutputs(connected: ["speakers", "airpods"], defaultUID: "airpods", defaultID: 101)
        model.refresh()
        #expect(system.live.isEmpty)
        system.refusesRoutes = false
        try await waitForRetry()
        #expect(system.live.map(\.outputUID) == ["airpods"])
    }

    @Test func wakingTriesFailedRoutesAgain() async throws {
        let model = modelWithAFailedRoute()
        try await waitForRetry()
        system.refusesRoutes = false
        model.didWake()
        #expect(system.live.count == 1)
        #expect(model.failedApps.isEmpty)
    }

    @Test func aRouteThatHasPlayedMayFailAndBeRetriedAgain() async throws {
        let model = modelWithAFailedRoute()
        system.refusesRoutes = false
        try await waitForRetry()
        let route = try #require(system.live.first)
        for frames: UInt64 in [512, 1024] {
            route.renderedFrames = frames
            model.checkRoutes()
        }
        system.refusesRoutes = true
        route.onConfigurationChange()
        #expect(system.live.isEmpty)
        system.refusesRoutes = false
        try await waitForRetry()
        #expect(system.live.count == 1)
    }
}
