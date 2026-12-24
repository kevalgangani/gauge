import Foundation
import SystemKit
import Testing

@testable import SoundFeature

struct AppAudioRulesTests {
    @Test func appKindsComeFromTheBundleIDOrZoomsName() {
        #expect(AppAudioRules.kind(id: "us.zoom.xos", name: "zoom.us") == .ownAudio)
        #expect(AppAudioRules.kind(id: "com.example.helper", name: "Zoom Workplace") == .ownAudio)
        #expect(AppAudioRules.kind(id: "com.ableton.live", name: "Live") == .ownAudio)
        #expect(AppAudioRules.kind(id: "com.microsoft.teams2", name: "Microsoft Teams") == .callApp)
        #expect(AppAudioRules.kind(id: "com.hnc.Discord", name: "Discord") == .callApp)
        #expect(AppAudioRules.kind(id: "com.spotify.client", name: "Spotify") == .normal)
    }

    @Test func savedSettingsWithMissingOrExtraFieldsStillRead() throws {
        let old = try JSONDecoder().decode(AppAudioSetting.self, from: Data(#"{"volume":0.5}"#.utf8))
        #expect(old == AppAudioSetting(volume: 0.5))
        let newer = try JSONDecoder().decode(
            AppAudioSetting.self, from: Data(#"{"isMuted":true,"outputUID":"x","future":3}"#.utf8))
        #expect(newer == AppAudioSetting(volume: 1, isMuted: true, outputUID: "x"))
        let entry = try JSONDecoder().decode(PriorityEntry.self, from: Data(#"{"uid":"u"}"#.utf8))
        #expect(entry == PriorityEntry(uid: "u", name: "u", isVirtual: false))
    }

    @Test func rulesDecideRoutingGainAndBoost() {
        #expect(!AppAudioRules.needsRoute(.standard))
        #expect(AppAudioRules.needsRoute(AppAudioSetting(volume: 1.2)))
        #expect(AppAudioRules.gain(AppAudioSetting(volume: 3)) == 4)
        #expect(AppAudioRules.gain(AppAudioSetting(volume: 0.5)) == 0.25)
        #expect(!AppAudioRules.needsRoute(AppAudioSetting(volume: 1.001)))
        #expect(AppAudioRules.gain(AppAudioSetting(volume: 0.7, isMuted: true)) == 0)
        #expect(AppAudioRules.isBoosted(1.4))
        #expect(!AppAudioRules.isBoosted(1))
        let english = Locale(identifier: "en_US")
        #expect(AppAudioRules.percentText(1.4, locale: english) == "140%")
        #expect(AppAudioRules.percentText(0.65, locale: english) == "65%")
        #expect(AppAudioRules.percentText(9, locale: english) == "200%")
        #expect(AppAudioRules.percentText(0.998, locale: english) == "99%")
        #expect(AppAudioRules.percentText(1.003, locale: english) == "101%")
        #expect(AppAudioRules.percentText(1, locale: english) == "100%")
    }

    @Test func orderIsPinnedFirstThenArrangedThenByName() {
        let ids = ["b", "a", "c", "d"]
        let ordered = AppAudioRules.ordered(ids, id: { $0 }, name: { $0 }, pinned: ["d"], arrangement: ["c"])
        #expect(ordered == ["d", "c", "a", "b"])
    }

    @Test func typedPercentsAcceptASignAndTheLocalesDecimal() {
        let german = Locale(identifier: "de_DE")
        #expect(SoundPercentField.percent(from: "140", locale: german) == 140)
        #expect(SoundPercentField.percent(from: " 62,5 % ", locale: german) == 62.5)
        #expect(SoundPercentField.percent(from: "loud", locale: german) == nil)
    }
}
