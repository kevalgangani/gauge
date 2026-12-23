import CoreAudio
import Foundation
import SystemKit
import Testing

@testable import SoundFeature

/// Pins what tells headphones from speakers, and which signal wins.
struct HeadphoneSignalsTests {
    private func check(
        _ name: String = "Audio", uid: String = "uid", source: UInt32? = nil, sourceName: String? = nil,
        terminals: [UInt32] = [], bluetooth: BluetoothAudioKind = .unknown
    ) -> Bool {
        SoundRules.isHeadphones(
            name: name, uid: uid, dataSource: source, dataSourceName: sourceName, terminalTypes: terminals,
            bluetooth: bluetooth)
    }

    @Test func theJackDecidesFirst() {
        #expect(check(source: audioDataSourceHeadphones, terminals: [0x0301]))
        // 'ispk', 'espk' and 'line'.
        for source: UInt32 in [0x6973_706B, 0x6573_706B, 0x6C69_6E65] {
            #expect(!check("AirPods", source: source, terminals: [kAudioStreamTerminalTypeHeadphones]))
        }
    }

    @Test func usbTerminalCodesCountLikeCoreAudios() {
        for headphones: UInt32 in [0x0302, 0x0303, 0x0402] { #expect(check(terminals: [headphones])) }
        for speaker: UInt32 in [0x0301, 0x0304, 0x0305, 0x0306, 0x0307, 0x0401, 0x0403, 0x0404, 0x0405] {
            #expect(!check("Headset", terminals: [speaker]))
        }
    }

    @Test func theFirstStreamThatSaysDecides() {
        let headphones = kAudioStreamTerminalTypeHeadphones
        let speaker = kAudioStreamTerminalTypeSpeaker
        #expect(!check(terminals: [speaker, headphones]))
        #expect(check(terminals: [headphones, speaker]))
        #expect(check(terminals: [kAudioStreamTerminalTypeUnknown, headphones]))
    }

    @Test func aDisplayIsNotHeadphones() {
        #expect(!check("Headphones", terminals: [kAudioStreamTerminalTypeHDMI]))
        #expect(!check("Headphones", terminals: [kAudioStreamTerminalTypeDisplayPort]))
    }

    @Test func aLineOrUnknownOutputIsLeftToItsName() {
        for terminal in [kAudioStreamTerminalTypeLine, kAudioStreamTerminalTypeUnknown, 0x0300] {
            #expect(check("USB Headset", terminals: [terminal]))
            #expect(!check("USB DAC", terminals: [terminal]))
        }
    }

    @Test func theBluetoothClassOutranksTheDriverAndTheName() {
        #expect(check("Keval's Pair", bluetooth: .headphones))
        #expect(check("Keval's Pair", terminals: [kAudioStreamTerminalTypeSpeaker], bluetooth: .headphones))
        #expect(!check("Earbuds Case", bluetooth: .speaker))
        #expect(check("Galaxy Buds4 Pro", bluetooth: .unknown))
    }

    @Test func aBluetoothDeviceIsNotGuessedAtWhileItIsLookedUp() {
        #expect(!check("AirPods Pro", bluetooth: .lookingUp))
        #expect(check("AirPods Pro", terminals: [kAudioStreamTerminalTypeHeadphones], bluetooth: .lookingUp))
    }

    @Test func theUIDAndTheSourceNameCountAsNames() {
        #expect(check("Desk", uid: "AppleUSBAudioEngine:Jabra:Jabra Evolve2 40:0001:1"))
        #expect(check(source: 7, sourceName: "Kopfhörer"))
        #expect(!check(source: 7, sourceName: "Lautsprecher"))
    }

    @Test(arguments: [
        "Keval's AirPods Max", "EarPods", "Powerbeats Pro 2", "Beats Studio Buds +", "BEATS SOLO 4", "WF-C510",
        "LE_WH-1000XM6", "MDR-ZX110", "LinkBuds S", "Galaxy Buds4 Pro", "Bose QuietComfort Ultra", "MOMENTUM 4",
        "ACCENTUM Plus", "ATH-M50xBT2", "Jabra Evolve2 65", "Poly Voyager Focus 2", "Plantronics Blackwire 3225",
        "Arctis Nova 7", "Kevals Kopfhörer", "Kevals Kopfho\u{308}rer", "Écouteurs de Keval",
        "Port de casque d’écoute", "Auriculares", "Fones de Ouvido", "Наушники Keval", "ヘッドフォン", "Keval的耳机",
    ]) func namesOfHeadphones(name: String) {
        #expect(HeadphoneSignals.isInName(name))
    }

    @Test(arguments: [
        "Bluetooth Speaker", "MacBook Pro Speakers", "Beats Pill", "SRS-XB43", "Bose SoundLink Flex",
        "Jabra Speak 510", "Poly Sync 20", "JBL Flip 6", "Wi-Fi 6 Speaker", "Bath-room", "Budström's HomePod",
        "Podcasting", "USB DAC", "",
    ]) func namesOfOtherOutputs(name: String) {
        #expect(!HeadphoneSignals.isInName(name))
    }
}

/// Pins looking up the class of a Bluetooth output.
@MainActor
struct BluetoothOutputKindsTests {
    private nonisolated static let report = Data(
        #"""
        {"SPBluetoothDataType": [{
          "controller_properties": {"controller_state": "attrib_on"},
          "device_connected": [
            {"Pair": {"device_address": "A8:91:3D:11:22:33", "device_minorType": "Headphones"}},
            {"Box": {"device_address": "00:81:2A:9C:7C:07", "device_minorType": "Speaker"}}],
          "device_not_connected": [
            {"Call": {"device_address": "00:81:2A:9C:7C:08", "device_minorType": "Headset"}},
            {"Plain": {"device_address": "00:81:2A:9C:7C:09"}}]
        }]}
        """#.utf8)

    private func output(_ name: String, uid: String) -> AudioDevice {
        AudioDevice(id: 9, uid: uid, name: name, transport: .bluetooth, hasOutput: true, hasInput: true)
    }

    @Test func theClassIsFoundByAddressThenByName() {
        func kind(_ name: String, _ uid: String) -> BluetoothAudioKind {
            BluetoothOutputKinds.kind(of: output(name, uid: uid), in: Self.report)
        }
        #expect(kind("Renamed", "A8-91-3D-11-22-33:output") == .headphones)
        #expect(kind("Pair", "00-81-2A-9C-7C-07:output") == .speaker)
        #expect(kind("Call", "something else") == .headphones)
        #expect(kind("Plain", "00-81-2A-9C-7C-09:output") == .unknown)
        #expect(kind("Stranger", "something else") == .unknown)
        #expect(BluetoothOutputKinds.kind(of: output("Pair", uid: ""), in: Data("?".utf8)) == .unknown)
    }

    @Test func eachOutputIsLookedUpOnceAndAnnounced() async {
        let device = output("Pair", uid: "A8-91-3D-11-22-33:output")
        let (reads, read) = AsyncStream.makeStream(of: Void.self)
        let (answers, found) = AsyncStream.makeStream(of: Void.self)
        let kinds = BluetoothOutputKinds {
            read.yield()
            return Self.report
        } onFound: {
            found.yield()
        }
        #expect(kinds.kind(of: device) == .lookingUp)
        #expect(kinds.kind(of: device) == .lookingUp)
        for await _ in answers { break }
        #expect(kinds.kind(of: device) == .headphones)
        read.finish()
        var count = 0
        for await _ in reads { count += 1 }
        #expect(count == 1)
    }

    @Test func aReportThatFailsLeavesTheNameToDecide() async {
        let device = output("AirPods", uid: "A8-91-3D-11-22-33:output")
        let (answers, found) = AsyncStream.makeStream(of: Void.self)
        let kinds = BluetoothOutputKinds {
            throw SystemKitError.commandFailed("system_profiler")
        } onFound: {
            found.yield()
        }
        _ = kinds.kind(of: device)
        for await _ in answers { break }
        #expect(kinds.kind(of: device) == .unknown)
    }
}
