import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import SoundFeature

/// Pins the colours that say something, as they are drawn: 1.7.0's for a boost, for what is muted, for
/// an app that plays and for the device in use.
@Suite(.serialized) @MainActor struct SoundColourTests {
    private enum Hue: Equatable {
        case blue, orange, red, green, grey, none
    }

    /// What is drawn in full colour at a place, in points from the top left.
    private func hue(_ image: NSBitmapImageRep, _ x: CGFloat, _ y: CGFloat) -> Hue {
        guard let color = image.color(x: x, y: y), color.alphaComponent > 0.9 else { return .none }
        let (red, green, blue) = (color.redComponent, color.greenComponent, color.blueComponent)
        if max(red, green, blue) - min(red, green, blue) < 0.12 { return .grey }
        if blue > red + 0.3 { return .blue }
        if green > red + 0.2 { return .green }
        return green > 0.4 ? .orange : .red
    }

    private func image(of view: some View, width: CGFloat) throws -> NSBitmapImageRep {
        try #require(ViewRenderer.image(of: view, width: width, isDark: false))
    }

    /// The colour near the start of a slider to 200%.
    private func fill(_ volume: Double, isMuted: Bool = false) throws -> Hue {
        let slider = SoundSlider(
            level: SoundLevel(.constant(volume)), maximum: 2, isMuted: isMuted, label: Text(verbatim: "Volume"),
            spokenValue: "")
        let image = try image(of: slider, width: 200)
        let middle = Int(image.size.height / 2)
        return try #require((middle - 3...middle + 3).map { hue(image, 12, CGFloat($0)) }.first { $0 != .none })
    }

    @Test func aSliderIsOrangePastOneHundredPercentAndGreyWhileMuted() throws {
        #expect(try fill(1) == .blue)
        #expect(try fill(1.5) == .orange)
        #expect(try fill(1, isMuted: true) == .grey && fill(1.5, isMuted: true) == .grey)
    }

    private func hues(_ view: some View, width: CGFloat) throws -> Set<Int> {
        let image = try image(of: view, width: width)
        var found: Set<Int> = []
        for x in 0..<Int(width) {
            for y in 0..<Int(image.size.height) {
                switch hue(image, CGFloat(x) + 0.5, CGFloat(y) + 0.5) {
                case .red: found.insert(0)
                case .green: found.insert(1)
                case .blue: found.insert(2)
                default: break
                }
            }
        }
        return found
    }

    @Test func theMicrophoneButtonIsRedWhileMicMuteIsOn() throws {
        func button(_ isActive: Bool) -> some View {
            SoundMuteButton(symbol: "mic.fill", isActive: isActive, label: Text(verbatim: "Mute")) {}
        }
        #expect(try hues(button(true), width: 26) == [0])
        #expect(try hues(button(false), width: 26).isEmpty)

        let sound = SampleSound()
        let section = SoundMicrophoneSection(microphone: sound.monitor.microphone)
        #expect(try !hues(section, width: 320).contains(0))
        sound.monitor.toggleMicMute()
        #expect(try hues(section, width: 320).contains(0))
    }

    /// The app has no icon here, so the green is the dot's.
    @Test func anAppThatPlaysHasAGreenDotUntilItIsMuted() throws {
        func icon(isPlaying: Bool, isMuted: Bool = false) -> some View {
            SoundAppIcon(
                app: AppAudioModel.App(
                    id: "app", name: "App", bundleURL: nil, isPlaying: isPlaying, isRunning: true,
                    setting: AppAudioSetting(isMuted: isMuted), isPinned: false)
            )
            .padding(4)
        }
        #expect(try hues(icon(isPlaying: true), width: 28) == [1])
        #expect(try hues(icon(isPlaying: false), width: 28).isEmpty)
        #expect(try hues(icon(isPlaying: true, isMuted: true), width: 28).isEmpty)
    }

    @Test(arguments: [SoundDeviceRow.Size.regular, .compact]) func theDeviceInUseIsBlue(size: SoundDeviceRow.Size)
        throws
    {
        func row(_ isSelected: Bool) -> some View {
            SoundDeviceRow(SampleSound.speakers, symbol: "speaker.fill", isSelected: isSelected, size: size) {}
        }
        #expect(try hues(row(true), width: 200) == [2])
        #expect(try hues(row(false), width: 200).isEmpty)
    }

    /// One device, one symbol: headphones in the list of outputs are headphones under Play through.
    @Test func headphonesLookLikeHeadphonesUnderPlayThrough() throws {
        func detail(areHeadphones: Bool) throws -> Data? {
            let sound = SampleSound { hardware, _ in hardware.headphones = areHeadphones ? [3] : [] }
            let app = try #require(sound.monitor.appAudio.apps.first)
            let view = SoundAppDetail(app: app, appAudio: sound.monitor.appAudio, sound: sound.monitor.model)
            return try image(of: view, width: 292).representation(using: .png, properties: [:])
        }
        #expect(try detail(areHeadphones: true) == detail(areHeadphones: true))
        #expect(try detail(areHeadphones: true) != detail(areHeadphones: false))
    }

    @Test func mutedIsWrittenInRed() throws {
        let sound = SampleSound()
        let row = { try #require(sound.monitor.appAudio.apps.first { $0.id == "com.apple.Music" }) }
        func percentHasRed() throws -> Bool {
            let view = SoundAppRow(app: try row(), appAudio: sound.monitor.appAudio, sound: sound.monitor.model)
            let image = try image(of: view, width: 292)
            // The volume's column, at the end.
            return (250..<292).contains { x in
                (0..<Int(image.size.height)).contains { hue(image, CGFloat(x) + 0.5, CGFloat($0) + 0.5) == .red }
            }
        }
        #expect(try !percentHasRed())
        sound.monitor.appAudio.toggleMute(app: "com.apple.Music")
        #expect(try percentHasRed())
    }
}
