import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import SoundFeature

/// Pins what the mouse and the keyboard do in the list of apps, in a window that takes them: rows and
/// sliders are dragged, and a volume is typed.
@Suite(.serialized, .survivesRunLoopStops) @MainActor struct SoundAppsMouseTests {
    private static let music = "com.apple.Music"

    // MARK: Typing a volume

    /// The field opens with the number selected, so what is typed replaces it.
    @Test func aVolumeCanBeTyped() async throws {
        let sound = SampleSound()
        try await onScreen(sound) { window, frame in
            let percent = try frame("Type a volume for Music")
            try await ActiveApp.click(CGPoint(x: percent.midX, y: percent.midY), in: window) {
                window.firstResponder is NSText
            }
            #expect((window.firstResponder as? NSText)?.string == "35")
            for (key, code) in [("8", UInt16(28)), ("0", 29), ("\r", 36)] {
                try await ActiveApp.press(key, code: code, in: window)
            }
        }
        #expect(sound.setting(Self.music).volume == 0.8)
    }

    // MARK: Order

    private func order(_ sound: SampleSound) -> [String] { sound.monitor.appAudio.apps.map(\.name) }

    @Test func rowsMoveForVoiceOver() async throws {
        let sound = SampleSound()
        let view = HostedView(sound.dropdown)
        let safari = try #require(try await view.element("Safari, playing"))
        #expect(safari.actionNames.isSuperset(of: ["Move Up", "Move Down", "Pin to Top", "Hide from List"]))
        #expect(safari.perform("Move Up"))
        #expect(order(sound) == ["Safari", "Music", "Podcasts"])
        #expect(try #require(try await view.element("Safari, playing")).perform("Pin to Top"))
        #expect(sound.monitor.appAudio.apps.first?.isPinned == true)
    }

    /// The dropdown in a window that takes the mouse, and where the element called `label` is in it.
    private func onScreen(
        _ sound: SampleSound, open: String? = nil,
        _ body: @MainActor (NSWindow, _ frame: @MainActor (String) throws -> CGRect) async throws -> Void
    ) async throws {
        try await ActiveApp.pretending {
            let selection = DisclosureSelection(openID: open.map(SoundAppRow.rowID))
            let window = Mouse.window(for: sound.dropdown.environment(\.disclosureSelection, selection))
            defer { window.close() }
            try await ActiveApp.bringToFront(window)
            let host = try #require(window.contentView)
            try await body(window) { label in
                let element = AccessibilityElement(of: host).all.first { $0.label.hasPrefix(label) }
                return window.convertFromScreen(try #require(element, "\(label)").frame)
            }
        }
    }

    /// Dragged by its name while all are closed. With one open, rows aren't equally high.
    @Test(arguments: [nil, "com.apple.podcasts"]) func rowsAreDraggedWhileNoneIsOpen(open: String?) async throws {
        let sound = SampleSound()
        try await onScreen(sound, open: open) { window, frame in
            let (start, end) = (try frame("Music, playing"), try frame("Safari, playing"))
            try await Mouse.drag(
                from: CGPoint(x: start.minX + 40, y: start.midY), to: CGPoint(x: start.minX + 40, y: end.midY - 6),
                in: window)
        }
        #expect(order(sound) == (open == nil ? ["Safari", "Music", "Podcasts"] : ["Music", "Safari", "Podcasts"]))
    }

    /// Four points are about a tenth of the way: from 90% to somewhere near the mark.
    @Test func aDragThatEndsNearOneHundredPercentEndsThere() async throws {
        let sound = SampleSound()
        sound.monitor.appAudio.setVolume(0.9, app: Self.music)
        try await onScreen(sound) { window, frame in
            let slider = try frame("Music volume")
            let knob = CGPoint(x: slider.minX + slider.width * 0.455, y: slider.midY)
            try await Mouse.drag(from: knob, to: CGPoint(x: knob.x + 4, y: knob.y), in: window)
        }
        #expect(sound.setting(Self.music).volume == 1)
    }

    /// The slider keeps its drags: none of them moves the row.
    @Test func draggingASliderMovesOnlyTheSlider() async throws {
        let sound = SampleSound()
        try await onScreen(sound) { window, frame in
            let slider = try frame("Music volume")
            try await Mouse.drag(
                from: CGPoint(x: slider.minX + slider.width * 0.175, y: slider.midY),
                to: CGPoint(x: slider.maxX - 2, y: slider.midY - 60), in: window)
        }
        #expect(order(sound) == ["Music", "Safari", "Podcasts"])
        #expect(sound.setting(Self.music).volume > 1.5)
    }
}
