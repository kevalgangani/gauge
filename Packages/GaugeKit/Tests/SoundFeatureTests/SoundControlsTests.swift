import AppKit
import GaugeCore
import GaugeTestSupport
import SwiftUI
import Testing

@testable import GaugeUI
@testable import SoundFeature

/// Pins the controls of Sound that a person uses with the mouse, the menu and the keyboard, one by one:
/// each does what it says, once.
@Suite(.showsNothing, .serialized, .survivesRunLoopStops) @MainActor struct SoundControlsTests {
    private static let music = "com.apple.Music"
    private let sound = SampleSound()

    // MARK: Buttons and sliders

    /// VoiceOver has the switch instead, so only a click reaches it.
    @Test func theRoundMicrophoneButtonTurnsMicMuteOnAndOff() async throws {
        try await sound.onScreen { window, frame in
            let slider = try frame("Input volume")
            let button = CGPoint(x: slider.minX - 8 - SoundDeviceRow.iconSize / 2, y: slider.midY)
            for isMuted in [true, false] {
                ActiveApp.clickAtOnce(button, in: window)
                #expect(sound.monitor.microphone.isMicMuted == isMuted)
            }
        }
    }

    /// Core Audio reports every write, and each of those reads everything again.
    @Test func oneStepIsOneWrite() async throws {
        let view = HostedView(sound.dropdown)
        for label in ["Output volume", "Input volume"] {
            let before = sound.hardware.writes
            try #require(try await view.element(label)).increment()
            #expect(sound.hardware.writes == before + 1, "\(label)")
        }
        try await ActiveApp.pretending {
            let pointer = SliderPointer(sound.dropdown)
            try await pointer.focus("Output volume")
            let before = sound.hardware.writes
            try pointer.arrow(isRight: true)
            #expect(sound.hardware.writes == before + 1)
        }
    }

    // MARK: The list of apps

    private var order: [String] { sound.monitor.appAudio.apps.map(\.name) }

    private func rightClick(on name: String, in view: HostedView) async throws -> NSMenu {
        let frame = try #require(try await view.element(name)).frame
        let place = CGPoint(x: frame.minX + 40, y: frame.midY)
        let click = try #require(
            NSEvent.mouseEvent(
                with: .rightMouseDown, location: view.window.convertPoint(fromScreen: place), modifierFlags: [],
                timestamp: 0, windowNumber: view.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                pressure: 1))
        return try #require(view.window.contentView?.menu(for: click))
    }

    @Test func aRightClickOffersWhatTheRowCanDo() async throws {
        let view = HostedView(sound.dropdown)
        func titles(_ name: String) async throws -> [String] {
            try await rightClick(on: name, in: view).items.filter { !$0.isSeparatorItem }.map(\.title)
        }
        #expect(try await titles("Music") == ["Pin to Top", "Hide from List", "Move Down"])
        #expect(try await titles("Safari") == ["Pin to Top", "Hide from List", "Move Up", "Move Down"])
        let menu = try await rightClick(on: "Safari", in: view)
        menu.performActionForItem(at: menu.indexOfItem(withTitle: "Hide from List"))
        #expect(sound.monitor.appAudio.hiddenApps == ["com.apple.Safari": "Safari"] && order == ["Music", "Podcasts"])
        sound.monitor.appAudio.togglePin(app: Self.music)
        // The label stays the same, so there is only the menu itself to wait for.
        var pinned: [String] = []
        for _ in 0..<200 where pinned.first != "Unpin" { pinned = try await titles("Music") }
        #expect(pinned == ["Unpin", "Hide from List"], "\(pinned)")
    }

    @Test func voiceOverMovesARowDownAndHidesIt() async throws {
        let view = HostedView(sound.dropdown)
        #expect(try #require(try await view.element("Music, playing")).perform("Move Down"))
        #expect(order == ["Safari", "Music", "Podcasts"])
        #expect(try #require(try await view.element("Music, playing")).perform("Hide from List"))
        #expect(order == ["Safari", "Podcasts"])
        #expect(sound.monitor.appAudio.hiddenApps == [Self.music: "Music"])
    }

    // MARK: Typing a volume

    /// Opens the field of Music's percentage, types `keys` and ends with `last`.
    private func type(_ keys: [(String, UInt16)], then last: (String, UInt16)) async throws {
        try await sound.onScreen { window, frame in
            let percent = try frame("Type a volume for Music")
            ActiveApp.clickAtOnce(CGPoint(x: percent.midX, y: percent.midY), in: window)
            #expect(await waitUntil { window.firstResponder is NSText })
            for (key, code) in keys + [last] { ActiveApp.pressAtOnce(key, code: code, in: window) }
            #expect(await waitUntil { !(window.firstResponder is NSText) })
        }
    }

    @Test func escapeLeavesTheVolumeAsItWas() async throws {
        try await type([("8", 28), ("0", 29)], then: ("\u{1B}", 53))
        #expect(sound.setting(Self.music).volume == 0.35)
    }

    /// Typed, 100% hands the app's sound straight back to macOS. The slider keeps it, or it would drop out.
    @Test func aTyped100PercentHandsTheSoundBack() async throws {
        let isRouted = { sound.apps.live.contains { $0.processObjectIDs == [21] } }
        #expect(isRouted())
        sound.monitor.appAudio.setVolume(1, app: Self.music)
        #expect(isRouted())
        sound.monitor.appAudio.setVolume(0.35, app: Self.music)
        try await type([("1", 18), ("0", 29), ("0", 29)], then: ("\r", 36))
        #expect(sound.setting(Self.music) == .standard)
        #expect(!isRouted())
    }

    /// Click "35%", and turn the app down with its slider: the old number must not come back.
    @Test func aVolumeChangedElsewhereClosesTheField() async throws {
        try await sound.onScreen { window, frame in
            let percent = try frame("Type a volume for Music")
            ActiveApp.clickAtOnce(CGPoint(x: percent.midX, y: percent.midY), in: window)
            #expect(await waitUntil { window.firstResponder is NSText })
            ActiveApp.pressAtOnce("9", code: 25, in: window)
            sound.monitor.appAudio.setVolume(0.1, app: Self.music)
            #expect(await waitUntil { !(window.firstResponder is NSText) })
            ActiveApp.pressAtOnce("\r", code: 36, in: window)
        }
        #expect(sound.setting(Self.music).volume == 0.1)
    }

    /// Nothing typed, nothing set: not by Return and not by clicking away.
    @Test func aFieldThatIsOnlyOpenedSetsNothing() async throws {
        let before = sound.apps.attempts
        try await type([], then: ("\r", 36))
        #expect(sound.setting(Self.music).volume == 0.35 && sound.apps.attempts == before)
        // As far as 100% by the slider, which keeps the sound with Gauge.
        sound.monitor.appAudio.setVolume(1, app: Self.music)
        let isRouted = { sound.apps.live.contains { $0.processObjectIDs == [21] } }
        #expect(isRouted())
        try await type([], then: ("\r", 36))
        #expect(isRouted())
        try await type([("1", 18), ("0", 29), ("0", 29)], then: ("\r", 36))
        #expect(!isRouted())
    }

    // MARK: Pages of System Settings

    @Test func theButtonsLeadToTheirPages() async throws {
        let real = SystemSettingsPage.openURL
        defer { SystemSettingsPage.openURL = real }
        var opened: [String] = []
        SystemSettingsPage.openURL = { address in
            opened.append(address.absoluteString)
            return true
        }
        let refused = SampleSound { _, apps in apps.refusesRoutes = true }
        try #require(try await HostedView(refused.dropdown).element("Open Privacy & Security")).press {
            !opened.isEmpty
        }
        #expect(opened == ["x-apple.systempreferences:com.apple.preference.security?Privacy_AudioCapture"])

        opened = []
        sound.monitor.preferences.finerVolumeSteps = true
        sound.monitor.preferences.volumeKeysNeedPermission = true
        let page = HostedView(form: sound.monitor.settingsSections(in: .options))
        let button = "Open \(String(localized: AccessibilityList.name)) Settings"
        try #require(try await page.element(button)).press { !opened.isEmpty }
        #expect(opened == ["x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"])
    }

    // MARK: Settings

    @Test func theOptionsExplainThemselves() async throws {
        let options = Form {
            sound.monitor.settingsSections(in: .options)
            Section { sound.monitor.settingsRows(in: .shortcut(id: "sound.micMute")) }
        }
        .formStyle(.grouped).frame(height: 1_000)
        let tags = Set(try await HostedView(options, width: 620).elements().map(\.help))
        for tag in [
            "When an output connects or disconnects, the first one below that is connected is used.",
            "When a microphone connects or disconnects, the first one below that is connected is used.",
            "The volume keys move in quarter steps, as with Option-Shift held.",
            "So the speakers don't play at the headphones' volume.", "Alert sounds and interface sounds.",
            "Unmuting in a call app's own controls turns Mic Mute off everywhere. Changing the input volume "
                + "isn't enough, unless the microphone can only be muted by its volume.",
        ] {
            #expect(tags.contains(tag), "\(tag)")
        }
    }

    @Test func soundEffectsPlayThroughTheOutputThatIsPicked() async throws {
        let page = HostedView(form: sound.monitor.settingsSections(in: .options))
        let popUp = try #require(
            try await page.elements().first { $0.role == NSAccessibility.Role.popUpButton.rawValue })
        popUp.choose("Studio Display") { sound.hardware.effectsID == 5 }
        #expect(sound.hardware.effectsID == 5)
        // The output in use stays.
        #expect(sound.hardware.defaultID == 3)
    }
}
