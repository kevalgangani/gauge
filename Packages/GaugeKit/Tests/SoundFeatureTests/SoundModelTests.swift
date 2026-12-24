import CoreAudio
import Foundation
import GaugeCore
import GaugeTestSupport
import SystemKit
import Testing

@testable import SoundFeature

/// An audio system held in memory: devices, the defaults, volumes and mutes on each side.
@MainActor
final class FakeSoundHardware: SoundHardware {
    var outputs: [AudioDevice]
    var inputs: [AudioDevice] = []
    /// Makes ``devices(_:)`` fail, answering an empty list.
    var listFails = false
    var lastListFailed: Bool { listFails }
    var defaultID: AudioObjectID?
    var defaultInputID: AudioObjectID?
    var volumes: [AudioObjectID: Float] = [:]
    var mutes: [AudioObjectID: Bool] = [:]
    var inputVolumes: [AudioObjectID: Float] = [:]
    var inputMutes: [AudioObjectID: Bool] = [:]
    var headphones: Set<AudioObjectID> = []
    /// Whether the inputs' drivers take their time: what they are told waits for ``settleInputs()``.
    var isSlow = false
    private var inputsWaiting: [() -> Void] = []
    /// Whether they still have something to do.
    var isBusy: Bool { !inputsWaiting.isEmpty }

    /// The inputs do the next `count` things they were told, and say so unless told otherwise.
    func settleInputs(_ count: Int = .max, saying: Bool = true) {
        for _ in 0..<min(count, inputsWaiting.count) {
            inputsWaiting.removeFirst()()
            if saying { report() }
        }
    }

    private func tellInput(_ change: @escaping () -> Void) {
        inputWrites += 1
        // In order, also once it is quick again.
        if isSlow || !inputsWaiting.isEmpty { inputsWaiting.append(change) } else { change() }
    }

    /// Inputs whose driver takes a mute and ignores it, but does what it is told of the level.
    var refusingSwitches: Set<AudioObjectID> = []
    /// Inputs whose driver takes writes and ignores them, reading back as before.
    var refusingInputs: Set<AudioObjectID> = []
    /// How many input mute and level writes were made.
    private(set) var inputWrites = 0
    /// How many changes of any kind were asked for.
    private(set) var writes = 0

    /// How a device does what it is told.
    enum Answer: Hashable {
        case atOnce
        /// Each volume arrives only after this many more were set.
        case late(Int)
        /// It rounds to steps of this size.
        case coarsely(Float)
        /// At once, and once more after this many others; see ``repeatOne()``.
        case twice(Int)
        case never
    }

    /// How each output answers; at once unless told.
    var answers: [AudioObjectID: Answer] = [:]
    /// What an output was told, and what it said its volume was then.
    struct Command {
        let id: AudioObjectID
        let volume: Float
        let before: Float
    }

    /// What the outputs were told, in order.
    private(set) var commands: [Command] = []
    private var waiting: [AudioObjectID: [Float]] = [:]

    private func tell(_ id: AudioObjectID, _ volume: Float) {
        commands.append(Command(id: id, volume: volume, before: volumes[id] ?? 0))
        switch answers[id] ?? .atOnce {
        case .atOnce: volumes[id] = volume
        case .coarsely(let step): volumes[id] = (volume / step).rounded() * step
        case .twice:
            volumes[id] = volume
            waiting[id, default: []].append(volume)
        case .never: break
        case .late(let count):
            waiting[id, default: []].append(volume)
            if waiting[id, default: []].count > count { volumes[id] = waiting[id]?.removeFirst() }
        }
    }

    /// Devices that can't say their volume for a moment, though they have one.
    var speechless: Set<AudioObjectID> = []

    /// Outputs that say everything twice say the next one once more, whatever they have done since.
    func repeatOne() {
        for (id, late) in waiting {
            guard case .twice(let count) = answers[id], late.count > count else { continue }
            volumes[id] = waiting[id]?.removeFirst()
        }
    }

    /// What they were told last is also what they say last.
    func repeatAll() {
        for (id, late) in waiting {
            guard case .twice = answers[id] else { continue }
            (volumes[id], waiting[id]) = (late.last ?? volumes[id], [])
        }
    }

    /// What was still on its way arrives.
    func settle() {
        for (id, late) in waiting { if let last = late.last { volumes[id] = last } }
        waiting = [:]
    }
    private(set) var observedOutputs: [AudioObjectID?] = []
    private var observers: [String: (device: AudioObjectID?, onChange: @MainActor () -> Void)] = [:]
    /// The devices somebody watches, one for each who does.
    var watched: [AudioObjectID] { observers.values.compactMap(\.device).sorted() }

    init(outputs: [AudioDevice], defaultID: AudioObjectID?) {
        self.outputs = outputs
        self.defaultID = defaultID
    }

    /// How often the devices were read.
    private(set) var reads = 0

    func devices(_ scope: AudioScope) -> [AudioDevice] {
        reads += 1
        guard !listFails else { return [] }
        return scope == .output ? outputs : inputs
    }
    func defaultDevice(_ scope: AudioScope) -> AudioObjectID? { scope == .output ? defaultID : defaultInputID }

    func setDefaultDevice(_ id: AudioObjectID, scope: AudioScope) throws {
        writes += 1
        if scope == .output { defaultID = id } else { defaultInputID = id }
    }

    func volume(_ id: AudioObjectID, scope: AudioScope) -> Float? {
        speechless.contains(id) ? nil : scope == .output ? volumes[id] : inputVolumes[id]
    }

    func setVolume(_ volume: Float, _ id: AudioObjectID, scope: AudioScope) throws {
        writes += 1
        if scope == .output {
            tell(id, volume)
        } else {
            tellInput { if !self.refusingInputs.contains(id) { self.inputVolumes[id] = volume } }
        }
    }

    func isMuted(_ id: AudioObjectID, scope: AudioScope) -> Bool? {
        scope == .output ? mutes[id] : inputMutes[id]
    }

    func setMuted(_ muted: Bool, _ id: AudioObjectID, scope: AudioScope) throws {
        writes += 1
        if scope == .output {
            mutes[id] = muted
        } else {
            tellInput {
                guard !self.refusingInputs.union(self.refusingSwitches).contains(id) else { return }
                self.inputMutes[id] = muted
            }
        }
    }

    func canSetVolume(_ id: AudioObjectID, scope: AudioScope) -> Bool {
        (scope == .output ? volumes[id] : inputVolumes[id]) != nil
    }
    func canMute(_ id: AudioObjectID, scope: AudioScope) -> Bool { isMuted(id, scope: scope) != nil }
    func isHeadphones(_ device: AudioDevice) -> Bool { headphones.contains(device.id) }
    var effectsID: AudioObjectID?
    var recording: Set<AudioObjectID> = []
    var displayVolumes: [String: Float] = [:]
    func displayVolume(_ device: AudioDevice) -> Float? { displayVolumes[device.uid] }
    func setDisplayVolume(_ volume: Float, _ device: AudioDevice) -> Bool {
        writes += 1
        guard displayVolumes[device.uid] != nil else { return false }
        displayVolumes[device.uid] = volume
        return true
    }
    func recordingDevices() -> Set<AudioObjectID> { recording }
    func soundEffectsDevice() -> AudioObjectID? { effectsID }
    func setSoundEffectsDevice(_ id: AudioObjectID) throws {
        writes += 1
        effectsID = id
    }

    func observe(key: String, device: AudioObjectID?, scope: AudioScope, onChange: @escaping @MainActor () -> Void) {
        if scope == .output { observedOutputs.append(device) }
        observers[key] = (device, onChange)
    }

    func stopObserving(key: String) { observers[key] = nil }

    /// What Core Audio does when something changes outside Gauge.
    func report() {
        for observer in observers.values { observer.onChange() }
    }

    /// The same for a change of one device: only who watches it hears of that.
    func report(_ device: AudioObjectID) {
        for observer in observers.values where observer.device == device { observer.onChange() }
    }
}

/// Pins the model: it reads and follows the system, switches outputs, sets volume and mute,
/// and lowers the volume when headphones disconnect.
@MainActor
struct SoundModelTests {
    private let speakers = device(1, "Speakers", transport: .builtIn)
    private let airPods = device(3, "AirPods", transport: .bluetooth)

    private func hardware() -> FakeSoundHardware {
        let hardware = FakeSoundHardware(outputs: [speakers, airPods], defaultID: 1)
        hardware.volumes = [1: 0.5, 3: 0.8]
        hardware.mutes = [1: false, 3: false]
        hardware.headphones = [3]
        return hardware
    }

    @Test func readsTheCurrentOutput() {
        let model = SoundModel(hardware: hardware())
        model.start()
        #expect(model.current == speakers)
        #expect(model.volume == 0.5)
        #expect(model.canSetVolume)
        #expect(model.outputs == [speakers, airPods])
    }

    @Test func followsChangesMadeElsewhere() {
        let hardware = hardware()
        let model = SoundModel(hardware: hardware)
        model.start()
        hardware.volumes[1] = 0.1
        hardware.report()
        #expect(model.volume == 0.1)
        hardware.defaultID = 3
        hardware.report()
        #expect(model.current == airPods)
        #expect(hardware.observedOutputs == [1, 3])
    }

    @Test func stoppingStopsFollowing() {
        let hardware = hardware()
        let model = SoundModel(hardware: hardware)
        model.start()
        model.stop()
        hardware.volumes[1] = 0.1
        hardware.report()
        #expect(model.volume == 0.5)
    }

    @Test func switchesToTheNextOutput() {
        let hardware = hardware()
        let model = SoundModel(hardware: hardware)
        model.start()
        model.selectNextOutput()
        #expect(hardware.defaultID == 3)
        #expect(model.current == airPods)
    }

    @Test func settingTheVolumeUnmutes() {
        let hardware = hardware()
        hardware.mutes[1] = true
        let model = SoundModel(hardware: hardware)
        model.start()
        model.setVolume(0.3)
        #expect(hardware.volumes[1] == 0.3)
        #expect(hardware.mutes[1] == false)
    }

    @Test func togglesMute() {
        let hardware = hardware()
        let model = SoundModel(hardware: hardware)
        model.start()
        model.toggleMute()
        #expect(model.isMuted)
        model.toggleMute()
        #expect(!model.isMuted)
    }

    @Test func aDeviceWithoutVolumeControlShowsNoVolume() {
        let hardware = hardware()
        hardware.volumes[1] = nil
        let model = SoundModel(hardware: hardware)
        model.start()
        #expect(model.volume == nil)
        #expect(!model.canSetVolume)
        model.setVolume(0.4)
        #expect(hardware.volumes[1] == nil)
    }

    @Test func headphonesDisconnectingLowersTheVolumeWhenTurnedOn() throws {
        let hardware = hardware()
        hardware.defaultID = 3
        let defaults = TestDefaults().defaults
        let preferences = SoundPreferences(defaults: defaults)
        preferences.lowersOnHeadphonesDisconnect = true
        preferences.disconnectVolume = 0.25
        hardware.volumes[1] = 0.9
        let monitor = SoundMonitor(
            hardware: hardware, preferences: preferences, settings: SettingsStore(defaults: defaults),
            defaults: defaults)
        monitor.model.start()
        // The AirPods turn off: they leave the list and macOS falls back to the speakers.
        hardware.outputs = [speakers]
        hardware.defaultID = 1
        hardware.report()
        #expect(hardware.volumes[1] == 0.25)
    }

    /// Headphones that went while Sound didn't run, or was only looked at, went long ago. The speakers have
    /// been at their volume since.
    @Test(arguments: [true, false]) func headphonesThatWentLongAgoLowerNothing(isLook: Bool) {
        let hardware = hardware()
        hardware.defaultID = 3
        let defaults = TestDefaults().defaults
        let preferences = SoundPreferences(defaults: defaults)
        preferences.lowersOnHeadphonesDisconnect = true
        let monitor = SoundMonitor(
            hardware: hardware, preferences: preferences, settings: SettingsStore(defaults: defaults),
            defaults: defaults)
        monitor.start(sampler: Sampler(interval: .seconds(60)))
        if isLook { monitor.setReadOnly(true) } else { monitor.stop() }
        hardware.outputs = [speakers]
        hardware.defaultID = 1
        hardware.volumes[1] = 0.9
        hardware.report()
        if isLook { monitor.setReadOnly(false) } else { monitor.start(sampler: Sampler(interval: .seconds(60))) }
        #expect(hardware.volumes[1] == 0.9)
    }

    /// It lowered the speakers, and then Sound stopped. The headphones come back meanwhile: the speakers still
    /// get their volume back.
    @Test func headphonesThatCameBackMeanwhilePutTheSpeakersBack() {
        let hardware = hardware()
        hardware.defaultID = 3
        hardware.volumes[1] = 0.9
        let defaults = TestDefaults().defaults
        let preferences = SoundPreferences(defaults: defaults)
        preferences.lowersOnHeadphonesDisconnect = true
        let monitor = SoundMonitor(
            hardware: hardware, preferences: preferences, settings: SettingsStore(defaults: defaults),
            defaults: defaults)
        monitor.model.start()
        (hardware.outputs, hardware.defaultID) = ([speakers], 1)
        hardware.report()
        #expect(hardware.volumes[1] == 0.25)
        monitor.model.stop()
        (hardware.outputs, hardware.defaultID) = ([speakers, airPods], 3)
        monitor.model.start()
        #expect(hardware.volumes[1] == 0.9)
    }

    @Test func headphonesDisconnectingLeavesTheVolumeWhenOff() throws {
        let hardware = hardware()
        hardware.defaultID = 3
        let defaults = TestDefaults().defaults
        let preferences = SoundPreferences(defaults: defaults)
        preferences.lowersOnHeadphonesDisconnect = false
        hardware.volumes[1] = 0.9
        let monitor = SoundMonitor(
            hardware: hardware, preferences: preferences, settings: SettingsStore(defaults: defaults),
            defaults: defaults)
        monitor.model.start()
        hardware.outputs = [speakers]
        hardware.defaultID = 1
        hardware.report()
        #expect(hardware.volumes[1] == 0.9)
    }

    @Test func theMenuBarShowsThePercentAndMute() {
        let hardware = hardware()
        let model = SoundModel(hardware: hardware)
        model.start()
        var reading = SoundMonitor.menuBarReading(model)
        #expect(reading.valueText == Formatters.percent(0.5))
        #expect(reading.symbolName == "speaker.wave.2.fill")
        model.toggleMute()
        reading = SoundMonitor.menuBarReading(model)
        #expect(reading.symbolName == "speaker.slash.fill")
        #expect(reading.fraction == 0)
    }
}
