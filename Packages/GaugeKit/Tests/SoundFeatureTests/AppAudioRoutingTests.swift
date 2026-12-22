import Foundation
import SystemKit
import Testing

@testable import SoundFeature

/// How the mixer routes, keeps and recovers apps' audio.
extension AppAudioModelTests {
    @Test func proAudioAndZoomAreLeftAlone() throws {
        let system = system()
        system.add(7, app: "us.zoom.xos", name: "zoom.us")
        system.add(8, app: "com.apple.logic10", name: "Logic Pro")
        let model = model(system, try defaults())
        model.setVolume(0.5, app: "us.zoom.xos")
        model.setVolume(0.5, app: "com.apple.logic10")
        #expect(model.apps.filter(\.managesOwnAudio).map(\.name) == ["Logic Pro", "zoom.us"])
        #expect(system.live.isEmpty)
    }

    @Test func callAppsAreLeftAloneUntilAllowed() throws {
        let system = system()
        system.add(7, app: "com.hnc.Discord", name: "Discord")
        let model = model(system, try defaults())
        model.setVolume(0.5, app: "com.hnc.Discord")
        #expect(model.apps.first { $0.id == "com.hnc.Discord" }?.isControllable == false)
        #expect(system.live.isEmpty)
        model.toggleCallAppControl(app: "com.hnc.Discord")
        #expect(system.live.count == 1)
        model.toggleCallAppControl(app: "com.hnc.Discord")
        #expect(system.live.isEmpty)
        #expect(model.apps.first { $0.id == "com.hnc.Discord" }?.setting.volume == 0.5)
    }

    @Test func aSavedVolumeAppliesToAnAppThatStartsLater() async throws {
        let defaults = try defaults()
        let earlier = model(system(), defaults)
        earlier.setVolume(0.5, app: "com.spotify.client")
        earlier.stopAll()

        let system = FakeAppAudio()
        let model = model(system, defaults)
        model.startIfNeeded()
        #expect(system.live.isEmpty)
        try await Task.sleep(for: .seconds(AppAudioModel.refreshGap))
        system.add(1, app: "com.spotify.client", name: "Spotify")
        system.report()
        #expect(system.live.count == 1)
    }

    @Test func withoutSavedSettingsCoreAudioIsNotFollowed() throws {
        let system = system()
        let model = model(system, try defaults())
        model.refresh()
        #expect(!system.isListening)
        model.setVolume(0.5, app: "com.apple.Notes")
        #expect(system.isListening)
        model.reset(app: "com.apple.Notes")
        #expect(!system.isListening)
    }

    @Test func aRouteBackAt100PercentStaysWhileTheAppPlays() throws {
        let system = system()
        let model = model(system, try defaults())
        model.setVolume(0.5, app: "com.spotify.client")
        model.setVolume(1, app: "com.spotify.client")
        #expect(system.live.count == 1)
        #expect(system.live.first?.gain == 1)
        system.add(1, app: "com.spotify.client", name: "Spotify", playing: false)
        model.refresh()
        #expect(system.live.isEmpty)
    }

    @Test func resetHandsTheAudioBackAtOnce() throws {
        let system = system()
        let model = model(system, try defaults())
        model.setVolume(0.5, app: "com.spotify.client")
        model.reset(app: "com.spotify.client")
        #expect(system.live.isEmpty)
    }

    @Test func aStuckRouteIsReplacedOnceThenLeftAlone() throws {
        let system = system()
        let model = model(system, try defaults())
        model.setVolume(0.5, app: "com.spotify.client")
        model.checkRoutes()
        model.checkRoutes()
        #expect(system.routes.count == 2)
        #expect(system.live.count == 1)
        model.checkRoutes()
        model.checkRoutes()
        #expect(system.routes.count == 2)
        #expect(system.live.isEmpty)
    }

    @Test func aRoutePlayingFramesIsNotStuck() throws {
        let system = system()
        let model = model(system, try defaults())
        model.setVolume(0.5, app: "com.spotify.client")
        model.checkRoutes()
        system.live.first?.renderedFrames = 512
        model.checkRoutes()
        #expect(system.routes.count == 1)
    }

    @Test func aFormatChangeRebuildsTheRoute() throws {
        let system = system()
        let model = model(system, try defaults())
        model.setVolume(0.5, app: "com.spotify.client")
        system.live.first?.onConfigurationChange()
        #expect(system.routes.count == 2)
        #expect(system.live.count == 1)
    }

    @Test func theRouteIsToldWhereTheAppPlays() throws {
        let system = system()
        system.add(7, app: "com.example.Player", name: "Player", devices: [100])
        let model = model(system, try defaults())
        model.setVolume(0.5, app: "com.example.Player")
        #expect(system.live.first?.appDevices == [100])
    }

    @Test func aQuietAppWithOnlyAVolumeChangeIsNotRoutedUntilItPlays() throws {
        let system = system()
        let model = model(system, try defaults())
        model.setVolume(0.5, app: "com.apple.Notes")
        #expect(system.live.isEmpty)
        #expect(model.resting == ["com.apple.Notes"])
        system.add(3, app: "com.apple.Notes", name: "Notes", playing: true)
        model.refresh()
        #expect(system.live.count == 1)
        #expect(model.resting.isEmpty)
    }

    @Test func aVolumeOnlyRouteIsReleasedAfterItsAppIsQuietAWhile() throws {
        let system = system()
        let model = model(system, try defaults())
        var clock = Date(timeIntervalSinceReferenceDate: 0)
        model.now = { clock }
        model.setVolume(0.5, app: "com.spotify.client")
        system.add(1, app: "com.spotify.client", name: "Spotify", playing: false)
        clock += AppAudioModel.quietRelease - 1
        model.checkRoutes()
        model.refresh()
        #expect(system.live.count == 1)
        clock += 1
        model.checkRoutes()
        #expect(system.live.isEmpty)
        #expect(model.resting == ["com.spotify.client"])
        system.add(1, app: "com.spotify.client", name: "Spotify", playing: true)
        model.refresh()
        #expect(system.live.count == 1)
        #expect(system.live.first?.gain == AudioVolumeCurve.gain(position: 0.5))
    }

    @Test func playingAgainRestartsTheQuietWait() throws {
        let system = system()
        let model = model(system, try defaults())
        var clock = Date(timeIntervalSinceReferenceDate: 0)
        model.now = { clock }
        model.setVolume(0.5, app: "com.spotify.client")
        clock += AppAudioModel.quietRelease - 1
        model.refresh()
        system.add(1, app: "com.spotify.client", name: "Spotify", playing: false)
        clock += AppAudioModel.quietRelease - 1
        model.refresh()
        #expect(system.live.count == 1)
    }

    @Test func mutedAndRedirectedAppsKeepTheirRouteWhileQuiet() throws {
        let system = system()
        let model = model(system, try defaults())
        var clock = Date(timeIntervalSinceReferenceDate: 0)
        model.now = { clock }
        model.toggleMute(app: "com.apple.Notes")
        model.setOutput("airpods", app: "com.apple.Safari")
        system.add(2, app: "com.apple.Safari", name: "Safari", playing: false)
        clock += AppAudioModel.quietRelease * 4
        model.checkRoutes()
        model.refresh()
        #expect(system.live.count == 2)
        #expect(model.resting.isEmpty)
    }
}
