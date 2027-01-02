import Foundation
import GaugeTestSupport
import Testing

@testable import ClipboardFeature

/// Pins what Clipboard's settings are at first, and the keys and words they are saved as.
@MainActor
@Suite struct ClipboardSettingsTests {
    private let store = TestDefaults()

    private var settings: ClipboardSettings { ClipboardSettings(defaults: store.defaults) }

    @Test func outOfTheBoxItIsOffAndPrivate() {
        let settings = settings
        #expect(!settings.isEnabled)
        #expect(!settings.opensAtEdge)
        #expect(settings.showsInMenuBar)
        #expect(settings.pastes)
        #expect(!settings.plainText)
        #expect(settings.separator == .newLine)
        #expect(!settings.playsSound)
        #expect(settings.keepsFor == .month)
        #expect(settings.sizeLimit == .mb500)
        #expect(settings.readsImages)
        #expect(!settings.linkPreviews)
        #expect(settings.removesTracking)
        #expect(settings.skipsPrivate)
        #expect(!settings.savesOtherDevices)
        #expect(settings.secrets == .hide)
        #expect(settings.hidesFromCapture)
        #expect(
            settings.skippedApps == ["com.apple.Passwords", "com.apple.keychainaccess", "com.1password.1password"])
        #expect(settings.skippedWords.isEmpty)
    }

    /// Nothing is written until the user changes something, so a better default can reach everyone.
    @Test func readingSavesNothing() {
        _ = settings
        #expect((store.defaults.persistentDomain(forName: store.name) ?? [:]).isEmpty)
    }

    @Test func everySettingIsSavedUnderItsKey() throws {
        let settings = settings
        settings.isEnabled = true
        settings.opensAtEdge = true
        settings.showsInMenuBar = false
        settings.pastes = false
        settings.plainText = true
        settings.separator = .comma
        settings.playsSound = true
        settings.keepsFor = .quarter
        settings.sizeLimit = .gb5
        settings.readsImages = false
        settings.linkPreviews = true
        settings.removesTracking = false
        settings.skipsPrivate = false
        settings.savesOtherDevices = true
        settings.secrets = .skip
        settings.hidesFromCapture = false
        settings.skippedApps = ["com.example.app"]
        settings.skippedWords = ["draft"]

        let expected: [String: any Equatable] = [
            "clipboard.enabled": true, "clipboard.opensAtEdge": true, "clipboard.showsInMenuBar": false,
            "clipboard.pastes": false, "clipboard.plainText": true, "clipboard.separator": "comma",
            "clipboard.playsSound": true, "clipboard.keepsFor": "quarter", "clipboard.sizeLimit": 5000,
            "clipboard.readsImages": false, "clipboard.linkPreviews": true, "clipboard.removesTracking": false,
            "clipboard.skipsPrivate": false, "clipboard.savesOtherDevices": true, "clipboard.secrets": "skip",
            "clipboard.hidesFromCapture": false,
            "clipboard.skippedApps": ["com.example.app"], "clipboard.skippedWords": ["draft"],
        ]
        let saved = try #require(store.defaults.persistentDomain(forName: store.name))
        #expect(saved as NSDictionary == expected as NSDictionary)

        let again = ClipboardSettings(defaults: store.defaults)
        #expect(again.isEnabled && again.opensAtEdge && !again.showsInMenuBar && !again.pastes && again.plainText)
        #expect(again.separator == .comma && again.playsSound)
        #expect(again.keepsFor == .quarter && again.sizeLimit == .gb5)
        #expect(!again.readsImages && again.linkPreviews && !again.removesTracking && !again.skipsPrivate)
        #expect(again.savesOtherDevices && again.secrets == .skip && !again.hidesFromCapture)
        #expect(again.skippedApps == ["com.example.app"] && again.skippedWords == ["draft"])
    }

    @Test func anUnknownSavedValueIsTheDefault() {
        store.defaults.set("semicolon", forKey: "clipboard.separator")
        store.defaults.set("decade", forKey: "clipboard.keepsFor")
        store.defaults.set(123, forKey: "clipboard.sizeLimit")
        store.defaults.set("shout", forKey: "clipboard.secrets")
        store.defaults.set("perhaps", forKey: "clipboard.pastes")
        store.defaults.set(7, forKey: "clipboard.skippedApps")
        let settings = settings
        #expect(settings.separator == .newLine)
        #expect(settings.keepsFor == .month)
        #expect(settings.sizeLimit == .mb500)
        #expect(settings.secrets == .hide)
        #expect(settings.pastes)
        #expect(settings.skippedApps.count == 3)
    }

    /// Someone who takes every app off the list means it.
    @Test func anEmptiedListStaysEmpty() {
        settings.skippedApps = []
        #expect(settings.skippedApps.isEmpty)
    }

    /// The words are saved, so they never change.
    @Test func theChoicesAreSavedAsTheseWords() {
        #expect(Separator.allCases.map(\.rawValue) == ["newLine", "space", "comma", "nothing"])
        #expect(KeepTime.allCases.map(\.rawValue) == ["day", "week", "month", "quarter", "forever"])
        #expect(SizeLimit.allCases.map(\.rawValue) == [250, 500, 1000, 5000])
        #expect(SecretHandling.allCases.map(\.rawValue) == ["hide", "skip", "save"])
    }

    @Test func theTimesAndSizesAreWhatTheyAreCalled() {
        let day: TimeInterval = 86_400
        #expect(KeepTime.allCases.map(\.seconds) == [day, 7 * day, 30 * day, 90 * day, nil])
        #expect(SizeLimit.allCases.map(\.bytes) == [250_000_000, 500_000_000, 1_000_000_000, 5_000_000_000])
    }
}
