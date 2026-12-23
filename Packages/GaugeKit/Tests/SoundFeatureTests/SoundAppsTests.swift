import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import SoundFeature

/// Pins the list of apps in the drawn dropdown: each one's volume, what opening it shows, and the
/// states 1.7.0 had on a page of its own.
@Suite(.serialized, .survivesRunLoopStops) @MainActor struct SoundAppsTests {
    private static let music = "com.apple.Music"
    private static let safari = "com.apple.Safari"
    private static let podcasts = "com.apple.podcasts"

    /// The section, as VoiceOver reads it.
    private func apps(_ sound: SampleSound, open: String? = nil) async throws -> [String] {
        let all = try await sound.spoken(open: open)
        let start = try #require(all.firstIndex(of: "App volume"), "\(all)")
        return Array(all[start...].prefix { $0 != "Microphone" })
    }

    /// The dropdown with the app `open`, and how to read what is in its open row.
    private func opened(_ app: String, of sound: SampleSound) -> (view: HostedView, selection: DisclosureSelection) {
        let selection = DisclosureSelection(openID: SoundAppRow.rowID(app))
        return (HostedView(sound.dropdown.environment(\.disclosureSelection, selection)), selection)
    }

    // MARK: The list

    @Test func eachAppHasASliderAndItsVolume() async throws {
        #expect(
            try await apps(SampleSound()) == [
                "App volume", "0 to 200%", "Music, playing, Collapsed", "Music volume, 35%",
                "Type a volume for Music, 35%",
                "Safari, playing, Collapsed", "Safari volume, 100%", "Type a volume for Safari, 100%",
                "Podcasts, Collapsed", "Podcasts volume, 150%", "Type a volume for Podcasts, 150%",
            ])
    }

    @Test func theSliderOfAClosedRowSetsTheVolume() async throws {
        let sound = SampleSound()
        let view = HostedView(sound.dropdown)
        let slider = try #require(try await view.element("Music volume"))
        #expect(slider.role == NSAccessibility.Role.slider.rawValue)
        slider.increment()
        #expect(sound.setting(Self.music).volume > 0.35)
        #expect(sound.setting(Self.safari).volume == 1)
    }

    /// Near 100% the slider holds on to it, so it is easy to land exactly there.
    @Test func theSliderHoldsOnToOneHundredPercent() {
        #expect(SoundAppRow.snapped(0.97) == 1 && SoundAppRow.snapped(1.03) == 1)
        #expect(SoundAppRow.snapped(0.95) == 0.95 && SoundAppRow.snapped(1.05) == 1.05)
    }

    @Test func mutedAndSentElsewhereAnAppSaysSo() async throws {
        let sound = SampleSound()
        sound.monitor.appAudio.toggleMute(app: Self.music)
        sound.monitor.appAudio.setOutput("out-5", app: Self.safari)
        let all = try await apps(sound)
        #expect(all.contains("Music volume, Muted") && all.contains("Type a volume for Music, Muted"))
        #expect(all.contains("Safari, playing, Studio Display, Collapsed"), "\(all)")
    }

    /// In another language the word for "Muted" can be twice as long: the name gives way, not the word.
    @Test func aLongWordInTheVolumesPlaceIsWhole() {
        func width(_ view: some View) -> CGFloat { NSHostingView(rootView: view).fittingSize.width }
        let word = Text(verbatim: "Stummgeschaltet").fontWeight(.semibold)
        let squeezed = HStack(spacing: 0) {
            Color.clear.frame(width: 60)
            word.soundVolumeColumn()
        }
        .frame(width: 80)
        #expect(width(word.soundVolumeColumn()) >= width(word))
        let image = ViewRenderer.image(of: squeezed.padding(.trailing, 60), width: 200, isDark: false)
        let drawn = image?.drawnColumns(in: 0...199)
        #expect((drawn.map { $0.upperBound - $0.lowerBound } ?? 0) > width(word) - 6)
    }

    @Test func pinnedAppsComeFirst() async throws {
        let sound = SampleSound(saved: ["sound.apps.pinned": [Self.podcasts]])
        let names = try await apps(sound).filter { $0.hasSuffix("Collapsed") }
        #expect(names == ["Podcasts, Collapsed", "Music, playing, Collapsed", "Safari, playing, Collapsed"])
    }

    // MARK: Typing a volume

    @Test func aVolumeCanBeTyped() async throws {
        let sound = SampleSound()
        try await ActiveApp.pretending {
            let view = HostedView(sound.dropdown)
            try #require(try await view.element("Type a volume for Music")).press()
            let fields = try await view.elements().filter { $0.role == NSAccessibility.Role.textField.rawValue }
            #expect(fields.count == 1)
            #expect(fields.first?.text == "35")
        }
    }

    // MARK: An open row

    @Test func aRowOpensInPlace() async throws {
        let sound = SampleSound()
        let view = HostedView(sound.dropdown)
        try #require(try await view.element("Music, playing")).press()
        let all = try await view.spoken()
        let start = try #require(all.firstIndex(of: "Music, playing, Expanded"), "\(all)")
        #expect(
            all[start...].prefix { !$0.hasPrefix("Safari") } == [
                "Music, playing, Expanded", "Music volume, 35%", "Type a volume for Music, 35%", "Mute", "Pin to Top",
                "Hide", "Play through", "Default Output", "AirPods Pro, Bluetooth", "MacBook Pro Speakers, Built-in",
                "Studio Display, Thunderbolt", "Reset to 100% and Default Output",
            ])
        // The others stay where they are, closed.
        #expect(all.contains("Safari, playing, Collapsed") && all.contains("Podcasts, Collapsed"))
        try #require(try await view.element("Music, playing")).press()
        #expect(try await !view.spoken().contains("Play through"))
    }

    /// The names of the apps are in the first lines; those in the open row come after.
    private func press(_ label: String, in view: HostedView, until effect: () -> Bool) async throws {
        let all = try await view.elements()
        let start = try #require(all.firstIndex { $0.text == "Expanded" })
        try #require(all[start...].first { $0.label == label }, "\(label)").press(until: effect)
    }

    @Test func theButtonsOfAnOpenRowDoWhatTheySay() async throws {
        let sound = SampleSound()
        let (view, selection) = opened(Self.music, of: sound)
        try await press("Mute", in: view) { sound.setting(Self.music).isMuted }
        #expect(sound.setting(Self.music).isMuted)
        try await press("Unmute", in: view) { !sound.setting(Self.music).isMuted }
        #expect(!sound.setting(Self.music).isMuted)

        let pinned = { sound.monitor.appAudio.apps.first { $0.id == Self.music }?.isPinned == true }
        try await press("Pin to Top", in: view, until: pinned)
        #expect(pinned())
        try await press("Unpin", in: view) { !pinned() }
        #expect(!pinned())

        try await press("Studio Display, Thunderbolt", in: view) { sound.setting(Self.music).outputUID != nil }
        #expect(sound.setting(Self.music).outputUID == "out-5")
        try await press("Default Output", in: view) { sound.setting(Self.music).outputUID == nil }
        #expect(sound.setting(Self.music).outputUID == nil)

        try await press("Reset to 100% and Default Output", in: view) { sound.setting(Self.music) == .standard }
        #expect(sound.setting(Self.music) == .standard)
        #expect(try await !view.elements().contains { $0.label.hasPrefix("Reset") })

        try await press("Hide", in: view) { sound.monitor.appAudio.hiddenApps[Self.music] != nil }
        #expect(sound.monitor.appAudio.hiddenApps == [Self.music: "Music"])
        #expect(selection.openID == nil)
    }

    @Test func theOutputInUseIsMarked() async throws {
        let sound = SampleSound()
        sound.monitor.appAudio.setOutput("out-1", app: Self.safari)
        let (view, _) = opened(Self.safari, of: sound)
        let all = try await view.elements()
        let start = try #require(all.firstIndex { $0.label == "Play through" || $0.text == "Play through" })
        let marked = all[start...].prefix { !$0.label.hasPrefix("Reset") }.filter(\.isSelected).map(\.label)
        #expect(marked == ["MacBook Pro Speakers, Built-in"])
    }

    /// 1.7.0's sentence, for an output that was unplugged while the row was open or before.
    @Test func aChosenOutputThatGoesIsExplained() async throws {
        let sound = SampleSound()
        sound.monitor.appAudio.setOutput("out-5", app: Self.music)
        let (view, _) = opened(Self.music, of: sound)
        let note =
            "The output chosen for this app isn't connected. It plays through the default output until it's back."
        #expect(try await !view.elements().contains { $0.text == note })
        sound.hardware.outputs = [SampleSound.airPods, SampleSound.speakers]
        sound.hardware.report()
        let all = try await view.elements()
        #expect(all.contains { $0.text == note })
        #expect(!all.contains { $0.label.hasPrefix("Studio Display") })
        // The choice is kept for when it is back.
        #expect(sound.setting(Self.music).outputUID == "out-5")
    }

    // MARK: Apps that come and go

    @Test func anAppThatStopsPlayingStaysListed() async throws {
        let sound = SampleSound()
        let (view, _) = opened(Self.music, of: sound)
        #expect(try await view.element("Music, playing")?.text == "Expanded")
        sound.apps.add(21, app: Self.music, name: "Music", playing: false)
        sound.monitor.appAudio.refresh()
        #expect(try await view.element("Music")?.spoken == "Music, Expanded")
    }

    /// As in 1.7.0: with the app its page goes, and the rest of the list is there.
    @Test func anAppThatQuitsTakesItsOpenRowAlong() async throws {
        let sound = SampleSound()
        let (view, _) = opened(Self.music, of: sound)
        sound.apps.running.removeAll { $0.identity.id == Self.music }
        sound.monitor.appAudio.refresh()
        let all = try await view.spoken()
        #expect(!all.contains { $0.hasPrefix("Music") } && !all.contains("Play through"))
        #expect(all.contains("Safari, playing, Collapsed"))
    }

    // MARK: Apps Gauge leaves alone

    @Test func anAppWithItsOwnAudioHasNoSlider() async throws {
        let sound = SampleSound { _, apps in apps.add(30, app: "com.apple.logic10", name: "Logic Pro") }
        let all = try await apps(sound, open: "com.apple.logic10")
        let start = try #require(all.firstIndex { $0.hasPrefix("Logic Pro") }, "\(all)")
        #expect(
            all[start...] == [
                "Logic Pro, playing, This app manages its own audio., Expanded", "Pin to Top", "Hide",
            ])
    }

    @Test func aCallAppIsLeftAloneUntilAllowed() async throws {
        let id = "com.hnc.Discord"
        let sound = SampleSound { _, apps in apps.add(31, app: id, name: "Discord") }
        let (view, _) = opened(id, of: sound)
        var all = try await view.spoken()
        #expect(all.contains("Discord, playing, Volume control is off to prevent echo., Expanded"), "\(all)")
        #expect(!all.contains { $0.hasPrefix("Discord volume") } && !all.contains("Play through"))
        #expect(
            all.contains(
                "Volume control is off so that people on a call don't hear an echo when you share audio."))

        let allow = try #require(
            try await view.elements().first { $0.label == "Allow volume control" }, "\(all)")
        allow.press { sound.monitor.appAudio.apps.first { $0.id == id }?.allowsControl == true }
        all = try await view.spoken()
        #expect(all.contains("Discord, playing, Expanded") && all.contains("Discord volume, 100%"))
        #expect(all.contains("Turn this off before sharing audio in a call, or others may hear an echo."))
        #expect(sound.defaults.stringArray(forKey: "sound.apps.callAppsAllowed") == [id.lowercased()])
    }

    // MARK: Without apps, permission or support

    @Test func withoutAppsItSaysSo() async throws {
        let sound = SampleSound { _, apps in apps.running = [] }
        #expect(try await apps(sound) == ["App volume", "No apps are playing audio."])
    }

    @Test func anOlderMacOSHasNoAppVolume() async throws {
        let sound = SampleSound { _, apps in apps.isSupported = false }
        #expect(try await apps(sound) == ["App volume", "Per-app volume needs macOS 14.2 or later."])
    }

    /// macOS asks once; after a no, a change fails until it is allowed in System Settings.
    @Test func withoutThePermissionItSaysWhereToAllowIt() async throws {
        let sound = SampleSound { _, apps in apps.refusesRoutes = true }
        let all = try await apps(sound)
        #expect(all.contains("Couldn't change Music. Allow Gauge under System Audio Recording."), "\(all)")
        #expect(all.last == "Open Privacy & Security")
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
