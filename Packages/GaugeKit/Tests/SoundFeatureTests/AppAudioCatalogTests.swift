import Testing

@testable import SoundFeature

/// Pins which apps the mixer leaves alone.
struct AppAudioCatalogTests {
    private func kind(_ id: String, _ name: String = "App") -> AppAudioKind {
        AppAudioRules.kind(id: id, name: name)
    }

    @Test(arguments: [
        "com.apple.logic10", "com.apple.garageband10", "com.apple.mainstage3", "com.avid.ProTools",
        "com.steinberg.cubase12", "com.steinberg.nuendo10", "com.presonus.studioone2", "com.motu.DigitalPerformer",
        "com.uaudio.luna", "com.native-instruments.Traktor Pro 3", "com.serato.seratodj", "com.bitwig.studio",
        "com.cockos.reaper", "com.image-line.flstudio", "com.cycling74.Max", "com.figure53.QLab.5",
        "com.pioneer.rekordbox.7.0", "com.algoriddim.djay-iphone-free", "org.mixxx.mixxx",
    ]) func appsPlayedLiveAreNeverTouched(id: String) {
        #expect(kind(id) == .ownAudio)
    }

    @Test func zoomAndItsHelpersAreNeverTouched() {
        #expect(kind("us.zoom.ZoomMeeting") == .ownAudio)
        #expect(kind("zoom.us.ZoomAgent") == .ownAudio)
        // An app without a bundle id is known by its process.
        #expect(kind("pid.812", "zoom.us") == .ownAudio)
        #expect(kind("pid.812", "Zoom") == .ownAudio)
        #expect(kind("com.example.photos", "Zoomer") == .normal)
        #expect(kind("com.example.photos", "Photo Zoom") == .normal)
    }

    @Test func everyVersionOfACallAppIsACallApp() {
        for id in ["com.hnc.DiscordCanary", "com.hnc.Discord.helper", "com.microsoft.teams", "com.microsoft.teams2"] {
            #expect(kind(id) == .callApp)
        }
    }

    @Test func otherAppsAreNormal() {
        for id in [
            "com.apple.Music", "com.apple.FinalCut", "com.apple.Safari", "com.google.Chrome",
            "com.tinyspeck.slackmacgap", "org.audacityteam.audacity", "com.microsoft.Outlook", "com.ableton", "",
            "pid.812",
        ] {
            #expect(kind(id) == .normal)
        }
    }
}
