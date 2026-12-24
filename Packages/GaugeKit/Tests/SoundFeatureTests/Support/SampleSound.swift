import AppKit
import CoreAudio
import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import SystemKit
import Testing

@testable import SoundFeature

/// Sound's module on a made-up Mac with the devices and apps of the design's boards. Nothing of it
/// reaches the real Mac: the devices, the apps, the notice of Mic Mute and the volume keys are fakes.
@MainActor
final class SampleSound {
    static let airPods = output(3, "AirPods Pro", .bluetooth)
    static let speakers = output(1, "MacBook Pro Speakers", .builtIn)
    static let display = output(5, "Studio Display", .thunderbolt)
    static let macMicrophone = input(10, "MacBook Pro Microphone", .builtIn)
    static let headsetMicrophone = input(13, "AirPods Pro", .bluetooth)

    let hardware: FakeSoundHardware
    let apps = FakeAppAudio()
    let monitor: SoundMonitor
    let defaults: UserDefaults
    var customization: DropdownCustomization? { monitor.dropdownCustomization }
    /// The notices of Mic Mute that would have been on the screen.
    private(set) var notices: [MicMuteNotice] = []
    /// How often the switch for finer volume keys was used. The real one asks for a permission.
    private(set) var volumeKeyChanges = 0
    private let store: TestDefaults

    /// `saved` is what 1.7.0 left in the settings. The app volumes of the boards are set unless
    /// something else was saved. The module runs with its dropdown open unless `isRunning` is false. With
    /// `announcesChanges` the settings say when they change, as the real ones do.
    init(
        saved: [String: Any] = [:], isRunning: Bool = true, announcesChanges: Bool = false,
        change: (FakeSoundHardware, FakeAppAudio) -> Void = { _, _ in }
    ) {
        store = TestDefaults(announcesChanges: announcesChanges)
        defaults = store.defaults
        hardware = FakeSoundHardware(outputs: [Self.airPods, Self.speakers, Self.display], defaultID: 3)
        hardware.volumes = [3: 0.45, 1: 0.6, 5: 0.5]
        hardware.mutes = [3: false, 1: false, 5: false]
        hardware.headphones = [3]
        hardware.effectsID = 1
        hardware.inputs = [Self.macMicrophone, Self.headsetMicrophone]
        hardware.defaultInputID = 10
        hardware.inputVolumes = [10: 0.7, 13: 0.5]
        hardware.inputMutes = [10: false, 13: false]
        apps.add(21, app: "com.apple.Music", name: "Music", bundleURL: Self.app("Music"))
        apps.add(22, app: "com.apple.Safari", name: "Safari", bundleURL: Self.safari)
        apps.add(23, app: "com.apple.podcasts", name: "Podcasts", playing: false, bundleURL: Self.app("Podcasts"))
        apps.isHeard = true
        change(hardware, apps)

        store.defaults.set(["com.apple.Music", "com.apple.Safari", "com.apple.podcasts"], forKey: "sound.apps.order")
        Self.saveVolumes(["com.apple.Music": 0.35, "com.apple.podcasts": 1.5], in: store.defaults)
        // No apps at the bottom: a click there would open one.
        store.defaults.set([String](), forKey: "dropdown.sound.apps")
        for (key, value) in saved { store.defaults.set(value, forKey: key) }
        monitor = SoundMonitor(
            hardware: hardware, appSystem: apps, preferences: SoundPreferences(defaults: store.defaults),
            settings: SettingsStore(defaults: store.defaults), defaults: store.defaults)
        // These two reach the real Mac: a notice on its screen, and a question about a permission.
        monitor.showNotice = { [weak self] in self?.notices.append($0) }
        monitor.preferences.onFinerVolumeStepsChanged = { [weak self] in self?.volumeKeyChanges += 1 }
        monitor.microphone.retryWaits = []
        SoundPercentField.signalsMistake = {}
        guard isRunning else { return }
        monitor.start(sampler: Sampler(interval: .seconds(60)))
        monitor.detailDidOpen()
    }

    isolated deinit { store.cleanUp() }

    /// Mic Mute goes by `clock`, and tries again as often as it really does.
    func goes(by clock: ManualClock) {
        monitor.microphone.clock = { clock.now }
        monitor.microphone.after = { clock.after($0, $1) }
        monitor.microphone.retryWaits = MicrophoneModel.muteRetries
    }

    /// The dropdown on a MacBook, whatever this Mac is.
    var dropdown: some View { monitor.detailView.environment(\.macKind, .laptop) }

    /// Every element of the dropdown, as VoiceOver reads it.
    func spoken(open: String? = nil) async throws -> [String] {
        let view = HostedView(
            dropdown.environment(\.disclosureSelection, DisclosureSelection(openID: open.map(SoundAppRow.rowID))))
        return try await view.spoken()
    }

    /// The dropdown in a window that takes the mouse and the keyboard, with the row of the app `open` open.
    /// `body` gets it and a way to ask where the element called something is in it.
    func onScreen(
        open: String? = nil,
        _ body: @MainActor (NSWindow, _ frame: @MainActor (String) throws -> CGRect) async throws -> Void
    ) async throws {
        try await ActiveApp.pretending {
            let selection = DisclosureSelection(openID: open.map(SoundAppRow.rowID))
            let window = Mouse.window(for: dropdown.environment(\.disclosureSelection, selection))
            defer { window.close() }
            ActiveApp.show(window)
            let host = try #require(window.contentView)
            try await body(window) { label in
                let element = AccessibilityElement(of: host).all.first { $0.label.hasPrefix(label) }
                return window.convertFromScreen(try #require(element, "\(label)").frame)
            }
        }
    }

    func setting(_ app: String) -> AppAudioSetting { monitor.appAudio.setting(app) }

    // MARK: Made-up things

    static func output(_ id: AudioObjectID, _ name: String, _ transport: AudioTransport) -> AudioDevice {
        AudioDevice(id: id, uid: "out-\(id)", name: name, transport: transport, hasOutput: true, hasInput: false)
    }

    static func input(_ id: AudioObjectID, _ name: String, _ transport: AudioTransport) -> AudioDevice {
        AudioDevice(id: id, uid: "in-\(id)", name: name, transport: transport, hasOutput: false, hasInput: true)
    }

    private static func app(_ name: String) -> URL { URL(filePath: "/System/Applications/\(name).app") }
    /// Where macOS keeps Safari; the one in Applications is an alias, drawn with an arrow.
    private static let safari = URL(filePath: "/System/Cryptexes/App/System/Applications/Safari.app")

    static func saveVolumes(_ volumes: [String: Double], in defaults: UserDefaults) {
        let settings = volumes.mapValues { AppAudioSetting(volume: $0) }
        defaults.set(try? JSONEncoder().encode(settings), forKey: "sound.apps.settings")
    }
}

extension AccessibilityElement {
    private var object: NSObject? { Mirror(reflecting: self).descendant("object") as? NSObject }

    /// Moves a slider one step down, as VoiceOver does.
    @MainActor func decrement() {
        let action = NSSelectorFromString("accessibilityPerformDecrement")
        guard let object, object.responds(to: action) else { return }
        object.perform(action)
    }

    /// Whether it has the keyboard.
    @MainActor var isFocused: Bool {
        let question = NSSelectorFromString("isAccessibilityFocused")
        guard let object, object.responds(to: question) else { return false }
        return object.value(forKey: "accessibilityFocused") as? Bool ?? false
    }

    /// Its value as VoiceOver says it. A slider also has a bare number, which `text` gives.
    @MainActor var spokenValue: String {
        guard role == NSAccessibility.Role.slider.rawValue, let object else { return text }
        let description = NSSelectorFromString("accessibilityValueDescription")
        guard object.responds(to: description) else { return text }
        return object.perform(description)?.takeUnretainedValue() as? String ?? text
    }
}

extension HostedView {
    /// What VoiceOver reads, element by element, without a slider's knob, which has no name.
    func spoken() async throws -> [String] {
        try await elements().map { element in
            [element.label, element.spokenValue].filter { !$0.isEmpty }.joined(separator: ", ")
        }.filter { !$0.isEmpty }
    }
}

extension SoundLevel {
    /// The volume of something without devices.
    init(_ volume: Binding<Double>) {
        self.init(id: { "one" }, volume: { volume.wrappedValue }, set: { volume.wrappedValue = $0 })
    }
}
