import AppKit
import GaugeTestSupport
import SwiftUI
import SystemKit
import Testing

@testable import SoundFeature

/// Pins the symbol of an output: the Mac's own speakers look like the Mac, as in macOS's Sound menu.
@Suite @MainActor struct DeviceSymbolTests {
    private func symbol(_ device: AudioDevice, isHeadphones: Bool = false, mac: MacKind? = .laptop) -> String {
        SoundRules.deviceSymbol(device, isHeadphones: isHeadphones, mac: mac)
    }

    /// Codes of every kind of Mac, as `hw.model` gives them. All are older than macOS 14: a macOS doesn't
    /// know the Macs that came after it.
    @Test(arguments: [
        ("MacBookPro18,3", MacKind.laptop), ("MacBookAir10,1", .laptop), ("Mac14,2", .laptop),
        ("iMac21,1", .iMac), ("iMacPro1,1", .iMac), ("Macmini9,1", .mini), ("Mac14,12", .mini),
        ("Mac14,13", .studio), ("Mac14,8", .tower), ("MacPro7,1", .tower),
    ])
    func macOSKnowsTheKindOfEveryMac(model: String, kind: MacKind) {
        #expect(MacKind(model: model) == kind)
    }

    /// A virtual Mac, one newer than this macOS, or a code that can't be read.
    @Test(arguments: ["VirtualMac2,1", "Mac99,1", "", nil]) func anUnknownMacHasNoKind(model: String?) {
        #expect(MacKind(model: model) == nil)
    }

    @Test(arguments: [MacKind.laptop, .iMac, .mini, .studio, .tower]) func everySymbolExists(kind: MacKind) {
        #expect(NSImage(systemSymbolName: kind.symbol, accessibilityDescription: nil) != nil)
    }

    @Test func theMacsOwnSpeakersLookLikeTheMac() {
        #expect(symbol(SampleSound.speakers) == "laptopcomputer")
        #expect(symbol(SampleSound.speakers, mac: .iMac) == "desktopcomputer")
        #expect(symbol(SampleSound.speakers, mac: .mini) == "macmini")
        // As in 1.7.0 where it isn't known.
        #expect(symbol(SampleSound.speakers, mac: nil) == "speaker.wave.2.fill")
    }

    /// The jack is a built-in output too, and so are the speakers of older Macs with headphones in it.
    @Test func theHeadphoneJackIsNoComputer() {
        let jack = AudioDevice(
            // Its uid alone says so.
            id: 7, uid: "BuiltInHeadphoneOutputDevice", name: "Klinke", transport: .builtIn,
            hasOutput: true, hasInput: false)
        let named = SampleSound.output(8, "External Headphones", .builtIn)
        for device in [jack, named] {
            #expect(symbol(device) == "headphones")
            #expect(symbol(device, isHeadphones: true) == "headphones")
        }
        #expect(symbol(SampleSound.speakers, isHeadphones: true) == "headphones")
    }

    @Test func otherOutputsKeepTheirSymbols() {
        #expect(symbol(SampleSound.display) == "display")
        #expect(symbol(SampleSound.output(9, "Dock", .usb)) == "speaker.wave.2.fill")
        #expect(symbol(SampleSound.output(9, "Speaker", .bluetooth)) == "hifispeaker.fill")
        #expect(symbol(SampleSound.output(9, "Kitchen", .airPlay)) == "airplayaudio")
    }

    /// In the list of outputs and under Play through.
    @Test func bothListsShowTheMac() throws {
        let sound = SampleSound { hardware, _ in hardware.outputs = [SampleSound.speakers] }
        let app = try #require(sound.monitor.appAudio.apps.first)
        func picture(_ view: some View, on mac: MacKind) throws -> Data? {
            let image = ViewRenderer.image(of: view.environment(\.macKind, mac), width: 292, isDark: false)
            return try #require(image).representation(using: .png, properties: [:])
        }
        let list = SoundOutputsSection(model: sound.monitor.model)
        let detail = SoundAppDetail(app: app, appAudio: sound.monitor.appAudio, sound: sound.monitor.model)
        #expect(try picture(list, on: .laptop) != picture(list, on: .mini))
        #expect(try picture(detail, on: .laptop) != picture(detail, on: .mini))
    }
}
