import CoreAudio
import SystemKit
import Testing

@testable import SoundFeature

func device(_ id: UInt32, _ name: String, transport: AudioTransport = .usb) -> AudioDevice {
    AudioDevice(id: id, uid: "uid-\(id)", name: name, transport: transport, hasOutput: true, hasInput: false)
}

/// Pins choosing the next output, telling when headphones disconnect, and the symbols.
struct SoundRulesTests {
    private let speakers = device(1, "Speakers", transport: .builtIn)
    private let usb = device(2, "USB DAC")
    private let airPods = device(3, "AirPods", transport: .bluetooth)

    @Test func nextOutputWrapsRound() {
        let outputs = [speakers, usb, airPods]
        #expect(SoundRules.nextOutput(after: "uid-1", in: outputs) == usb)
        #expect(SoundRules.nextOutput(after: "uid-3", in: outputs) == speakers)
    }

    @Test func nextOutputStartsAtTheFirstWhenTheCurrentIsUnlisted() {
        #expect(SoundRules.nextOutput(after: nil, in: [speakers, usb]) == speakers)
        #expect(SoundRules.nextOutput(after: "gone", in: [speakers, usb]) == speakers)
    }

    @Test func nextOutputNeedsAnotherDevice() {
        #expect(SoundRules.nextOutput(after: "uid-1", in: [speakers]) == nil)
        #expect(SoundRules.nextOutput(after: nil, in: []) == nil)
    }

    @Test func unpluggingTheJackDisconnectsHeadphones() {
        let before = SoundOutputState(uid: "uid-1", isHeadphones: true)
        let after = SoundOutputState(uid: "uid-1", isHeadphones: false)
        #expect(SoundRules.headphonesDisconnected(previous: before, current: after, connectedUIDs: ["uid-1"]))
    }

    @Test func aHeadsetLeavingTheListDisconnectsHeadphones() {
        let before = SoundOutputState(uid: "uid-3", isHeadphones: true)
        let after = SoundOutputState(uid: "uid-1", isHeadphones: false)
        #expect(SoundRules.headphonesDisconnected(previous: before, current: after, connectedUIDs: ["uid-1"]))
    }

    @Test func switchingAwayFromHeadphonesOnPurposeDoesNot() {
        let before = SoundOutputState(uid: "uid-3", isHeadphones: true)
        let after = SoundOutputState(uid: "uid-1", isHeadphones: false)
        #expect(
            !SoundRules.headphonesDisconnected(previous: before, current: after, connectedUIDs: ["uid-1", "uid-3"]))
    }

    @Test func speakersChangingDoesNot() {
        let before = SoundOutputState(uid: "uid-1", isHeadphones: false)
        #expect(!SoundRules.headphonesDisconnected(previous: before, current: nil, connectedUIDs: []))
        #expect(!SoundRules.headphonesDisconnected(previous: nil, current: before, connectedUIDs: ["uid-1"]))
    }

    @Test func headphonesAreKnownByTerminalJackOrName() {
        func check(_ name: String, source: UInt32? = nil, terminals: [UInt32] = []) -> Bool {
            SoundRules.isHeadphones(
                name: name, uid: "uid", dataSource: source, dataSourceName: nil, terminalTypes: terminals)
        }
        #expect(check("MacBook Pro Speakers", source: audioDataSourceHeadphones))
        #expect(!check("MacBook Pro Speakers", source: 0x6973_706B))
        #expect(check("Alex's AirPods Pro"))
        #expect(check("Sony WH-1000XM5"))
        #expect(!check("Bluetooth Speaker"))
        #expect(check("USB Audio", terminals: [kAudioStreamTerminalTypeHeadphones]))
        #expect(!check("AirPods case speaker", terminals: [kAudioStreamTerminalTypeSpeaker]))
    }

    @Test func theCycleMovesOnlyBetweenPickedOutputs() {
        let outputs = [speakers, usb, airPods]
        #expect(SoundRules.nextOutput(after: "uid-1", in: outputs, cycle: ["uid-1", "uid-3"])?.uid == "uid-3")
        #expect(SoundRules.nextOutput(after: "uid-2", in: outputs, cycle: ["uid-3"])?.uid == "uid-3")
        #expect(SoundRules.nextOutput(after: "uid-3", in: outputs, cycle: ["uid-3"]) == nil)
        #expect(SoundRules.nextOutput(after: "uid-1", in: outputs, cycle: ["gone"]) == nil)
    }

    @Test func speakerSymbolFollowsVolumeAndMute() {
        #expect(SoundRules.speakerSymbol(volume: 0.8, isMuted: true) == "speaker.slash.fill")
        #expect(SoundRules.speakerSymbol(volume: 0, isMuted: false) == "speaker.slash.fill")
        #expect(SoundRules.speakerSymbol(volume: nil, isMuted: false) == "speaker.slash.fill")
        #expect(SoundRules.speakerSymbol(volume: 0.2, isMuted: false) == "speaker.wave.1.fill")
        #expect(SoundRules.speakerSymbol(volume: 0.5, isMuted: false) == "speaker.wave.2.fill")
        #expect(SoundRules.speakerSymbol(volume: 0.9, isMuted: false) == "speaker.wave.3.fill")
    }
}
