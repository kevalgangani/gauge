import CoreAudio
import Foundation
import GaugeTestSupport
import SystemKit
import Testing

@testable import SoundFeature

@MainActor
struct AppAudioModelTests {
    func defaults() throws -> UserDefaults { TestDefaults().defaults }

    func model(_ system: FakeAppAudio, _ defaults: UserDefaults, defaultUID: String? = "speakers")
        -> AppAudioModel
    {
        AppAudioModel(system: system, defaults: defaults) {
            AppAudioOutputs(
                connected: ["speakers", "airpods"], defaultUID: defaultUID, defaultID: 100,
                transports: [100: .builtIn, 101: .bluetooth, 102: .virtual])
        }
    }

    func system() -> FakeAppAudio {
        let system = FakeAppAudio()
        system.add(1, app: "com.spotify.client", name: "Spotify")
        system.add(2, app: "com.apple.Safari", name: "Safari")
        system.add(3, app: "com.apple.Notes", name: "Notes", playing: false)
        return system
    }

    @Test func listsEveryAppWithAudioByName() throws {
        let model = model(system(), try defaults())
        model.refresh()
        #expect(model.apps.map(\.name) == ["Notes", "Safari", "Spotify"])
    }

    @Test func hidingInactiveAppsKeepsPlayingPinnedAndChangedOnes() throws {
        let system = system()
        system.add(4, app: "com.apple.Music", name: "Music", playing: false)
        system.add(5, app: "com.apple.TV", name: "TV", playing: false)
        let model = model(system, try defaults())
        model.hidesInactiveApps = true
        #expect(model.apps.map(\.name) == ["Safari", "Spotify"])
        model.togglePin(app: "com.apple.Music")
        model.setVolume(0.5, app: "com.apple.TV")
        #expect(model.apps.map(\.name) == ["Music", "Safari", "Spotify", "TV"])
    }

    @Test func aHiddenAppIsNotListedOrRoutedUntilShown() throws {
        let system = system()
        let model = model(system, try defaults())
        model.setVolume(0.5, app: "com.spotify.client")
        model.hide(app: "com.spotify.client")
        #expect(!model.apps.contains { $0.id == "com.spotify.client" })
        #expect(model.hiddenApps == ["com.spotify.client": "Spotify"])
        #expect(system.live.isEmpty)
        model.show(app: "com.spotify.client")
        #expect(model.apps.contains { $0.id == "com.spotify.client" })
        #expect(system.live.count == 1)
    }

    @Test func appsKeepTheOrderTheyWereDraggedInto() throws {
        let defaults = try defaults()
        let model = model(system(), defaults)
        model.refresh()
        model.move(app: "com.spotify.client", to: 0)
        #expect(model.apps.map(\.name) == ["Spotify", "Notes", "Safari"])
        let relaunched = self.model(system(), defaults)
        relaunched.refresh()
        #expect(relaunched.apps.map(\.name) == ["Spotify", "Notes", "Safari"])
    }

    @Test func soundNoAppOwnsIsListedAsOtherAudioWhilePlaying() throws {
        let system = system()
        system.running.append(
            (
                AudioProcess(objectID: 20, pid: 20, bundleID: "", isPlaying: true),
                AppIdentity(id: "", name: "", bundleURL: nil)
            ))
        system.unowned = [20]
        let model = model(system, try defaults())
        model.refresh()
        #expect(model.apps.contains { $0.id == AppAudioRules.otherAudioID })
        system.running.removeAll { $0.process.objectID == 20 }
        system.running.append(
            (
                AudioProcess(objectID: 20, pid: 20, bundleID: "", isPlaying: false),
                AppIdentity(id: "", name: "", bundleURL: nil)
            ))
        model.refresh()
        #expect(!model.apps.contains { $0.id == AppAudioRules.otherAudioID })
    }

    @Test func aTypedReturnTo100PercentHandsTheAudioBack() throws {
        let system = system()
        let model = model(system, try defaults())
        model.setVolume(0.5, app: "com.spotify.client")
        model.setVolume(1, app: "com.spotify.client", typed: true)
        #expect(system.live.isEmpty)
    }

    @Test func untouchedAppsAreNotRouted() throws {
        let system = system()
        model(system, try defaults()).refresh()
        #expect(system.routes.isEmpty)
    }

    @Test func changingAVolumeRoutesThatAppOnly() throws {
        let system = system()
        let model = model(system, try defaults())
        model.refresh()
        model.setVolume(1.4, app: "com.spotify.client")
        #expect(system.live.count == 1)
        #expect(system.live.first?.processObjectIDs == [1])
        #expect(system.live.first?.outputUID == "speakers")
        #expect(system.live.first?.gain == AudioVolumeCurve.gain(position: 1.4))
    }

    @Test func movingTheSliderAdjustsTheSameRoute() throws {
        let system = system()
        let model = model(system, try defaults())
        model.setVolume(0.5, app: "com.spotify.client")
        model.setVolume(0.3, app: "com.spotify.client")
        #expect(system.routes.count == 1)
        #expect(system.live.first?.gain == AudioVolumeCurve.gain(position: 0.3))
    }

    @Test func muteIsAZeroGain() throws {
        let system = system()
        let model = model(system, try defaults())
        model.toggleMute(app: "com.apple.Safari")
        #expect(system.live.first?.gain == 0)
    }

    @Test func backToStandardStopsTheRoute() throws {
        let system = system()
        let model = model(system, try defaults())
        model.setVolume(0.5, app: "com.spotify.client")
        model.reset(app: "com.spotify.client")
        #expect(system.live.isEmpty)
    }

    @Test func choosingAnOutputRoutesThere() throws {
        let system = system()
        let model = model(system, try defaults())
        model.setOutput("airpods", app: "com.spotify.client")
        #expect(system.live.first?.outputUID == "airpods")
        #expect(system.live.first?.gain == 1)
    }

    @Test func aMissingChosenOutputFallsBackToTheDefault() throws {
        let system = system()
        let model = model(system, try defaults())
        model.setOutput("gone", app: "com.spotify.client")
        #expect(system.live.first?.outputUID == "speakers")
    }

    @Test func anAppQuittingStopsItsRoute() throws {
        let system = system()
        let model = model(system, try defaults())
        model.setVolume(0.5, app: "com.spotify.client")
        system.running.removeAll { $0.identity.id == "com.spotify.client" }
        model.refresh()
        #expect(system.live.isEmpty)
    }

    @Test func aNewProcessOfTheAppIsRoutedToo() throws {
        let system = system()
        let model = model(system, try defaults())
        model.setVolume(0.5, app: "com.apple.Safari")
        system.add(9, app: "com.apple.Safari", name: "Safari")
        model.refresh()
        #expect(system.live.map(\.processObjectIDs) == [[2, 9]])
    }

    @Test func aRefusedRouteIsReportedAndNotRetriedUntilChanged() throws {
        let system = system()
        system.refusesRoutes = true
        let model = model(system, try defaults())
        model.setVolume(0.5, app: "com.spotify.client")
        #expect(model.failedApps == ["Spotify"])
        system.refusesRoutes = false
        model.refresh()
        #expect(system.live.isEmpty)
        model.setVolume(0.6, app: "com.spotify.client")
        #expect(system.live.count == 1)
        #expect(model.failedApps.isEmpty)
    }

    @Test func pinnedAppsComeFirstAndStayListed() throws {
        let system = system()
        let model = model(system, try defaults())
        model.togglePin(app: "com.apple.Notes")
        #expect(model.apps.map(\.name) == ["Notes", "Safari", "Spotify"])
        #expect(model.apps.first?.isPinned == true)
    }

    @Test func settingsAreRestoredAtLaunch() throws {
        let system = system()
        let defaults = try defaults()
        model(system, defaults).setVolume(0.5, app: "com.spotify.client")
        let relaunched = FakeAppAudio()
        relaunched.running = system.running
        let model = model(relaunched, defaults)
        model.startIfNeeded()
        #expect(relaunched.live.first?.gain == AudioVolumeCurve.gain(position: 0.5))
    }

    @Test func nothingHappensWithoutSupport() throws {
        let system = system()
        system.isSupported = false
        let model = model(system, try defaults())
        model.setVolume(0.5, app: "com.spotify.client")
        #expect(model.apps.isEmpty)
        #expect(system.routes.isEmpty)
    }

}
