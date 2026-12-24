import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import SoundFeature

/// Writes pictures of the dropdown to GAUGE_RENDER_DIR: sound.png and sound-open.png, to compare with
/// Sound.png and SoundOpen.png, and every state the boards don't have. Without the folder it only
/// checks that each is drawn.
@Suite(.serialized) @MainActor struct SoundRenderTests {
    private func write(_ sound: SampleSound, _ name: String, open: String? = nil) throws {
        let view = sound.dropdown
            .environment(\.dropdownCommand, sound.monitor.menuItems.first)
            .environment(\.openModuleSettings) {}
            .environment(\.dropdownVisibleHeight, 2_000)
            .environment(\.disclosureSelection, DisclosureSelection(openID: open.map(SoundAppRow.rowID)))
            .background(Color(nsColor: .windowBackgroundColor))
        #expect(try #require(ViewRenderer.image(of: view, width: 320, isDark: false)).size.height > 100)
        try ViewRenderer.write(view, named: name, width: 320)
    }

    @Test func asOnTheBoards() throws {
        try write(SampleSound(), "sound")
        try write(SampleSound(), "sound-open", open: "com.apple.Music")
    }

    @Test func outputs() throws {
        let muted = SampleSound()
        muted.monitor.model.toggleMute()
        try write(muted, "sound-muted")
        try write(SampleSound { hardware, _ in hardware.volumes[3] = nil }, "sound-no-volume-control")
        try write(
            SampleSound { hardware, apps in
                (hardware.outputs, hardware.defaultID) = ([], nil)
                (hardware.inputs, hardware.defaultInputID) = ([], nil)
                apps.running = []
            }, "sound-nothing-connected")
        try write(SampleSound { hardware, _ in hardware.listFails = true }, "sound-not-readable")
        try write(
            SampleSound { hardware, _ in
                hardware.outputs = [SampleSound.output(6, "Kitchen", .airPlay), SampleSound.speakers]
                (hardware.defaultID, hardware.volumes[6]) = (6, 0.3)
            }, "sound-airplay")
    }

    /// The output's row when its section is hidden, and two outputs of one name.
    @Test func outputsInWords() throws {
        let order = ["outputs", "mixer", "input", "apps"]
        let hidden: [String: Any] = ["dropdown.sound.sections": order, "dropdown.sound.hidden": ["outputs"]]
        try write(SampleSound(saved: hidden), "sound-output-hidden")
        try write(
            SampleSound { hardware, _ in (hardware.volumes[3], hardware.mutes[3]) = (nil, true) },
            "sound-no-volume-control-muted")
        try write(
            SampleSound { hardware, _ in
                hardware.outputs = [
                    SampleSound.output(6, "Kitchen", .airPlay), SampleSound.output(7, "Kitchen", .hdmi),
                    SampleSound.speakers, SampleSound.output(8, "External Headphones", .builtIn),
                ]
                (hardware.defaultID, hardware.volumes[6]) = (6, 0.3)
            }, "sound-two-of-one-name", open: "com.apple.Music")
    }

    @Test func apps() throws {
        let changed = SampleSound(saved: ["sound.apps.pinned": ["com.apple.podcasts"]])
        changed.monitor.appAudio.toggleMute(app: "com.apple.Music")
        changed.monitor.appAudio.setOutput("out-5", app: "com.apple.Safari")
        try write(changed, "sound-apps-changed")
        changed.hardware.outputs = [SampleSound.airPods, SampleSound.speakers]
        changed.hardware.report()
        try write(changed, "sound-output-gone", open: "com.apple.Safari")

        let left = SampleSound { _, apps in
            apps.add(30, app: "com.apple.logic10", name: "Logic Pro")
            apps.add(31, app: "com.hnc.Discord", name: "Discord")
        }
        try write(left, "sound-call-app", open: "com.hnc.Discord")
        left.monitor.appAudio.toggleCallAppControl(app: "com.hnc.Discord")
        try write(left, "sound-call-app-allowed", open: "com.hnc.Discord")
        try write(SampleSound { _, apps in apps.refusesRoutes = true }, "sound-no-permission")
        try write(SampleSound { _, apps in apps.isSupported = false }, "sound-older-macos")
    }

    @Test func microphones() throws {
        let muted = SampleSound { hardware, _ in
            hardware.inputs.append(SampleSound.input(14, "Webcam", .usb))
            hardware.recording = [14]
        }
        muted.monitor.toggleMicMute()
        try write(muted, "sound-mic-mute")
        let open = SampleSound { hardware, _ in hardware.refusingInputs = [10] }
        open.monitor.toggleMicMute()
        try write(open, "sound-mic-mute-not-confirmed")
        let chosen = SampleSound()
        chosen.monitor.microphone.select(SampleSound.headsetMicrophone)
        try write(chosen, "sound-microphone-chosen")
        try write(SampleSound(saved: ["sound.mic.preferred": "in-99"]), "sound-microphone-away")
    }

    @Test func notices() throws {
        let notices: [(String, MicMuteNotice)] = [
            ("on", .init(state: .muted, shortcut: "⌃⌥M")), ("on-without-shortcut", .init(state: .muted, shortcut: nil)),
            ("on-not-confirmed", .init(state: .on, shortcut: "⌃⌥M")), ("off", .init(state: .off, shortcut: nil)),
            ("at-launch", .init(state: .muted, shortcut: nil, isReminder: true)),
        ]
        for (name, notice) in notices {
            let view = MicMuteNoticeView(notice: notice).padding(20)
                .background(Color(nsColor: .windowBackgroundColor))
            // As wide as its texts, as the panel that shows it is: longer in some languages.
            let width = max(280, NSHostingView(rootView: view).fittingSize.width)
            #expect(try #require(ViewRenderer.image(of: view, width: width, isDark: false)).size.height == 104)
            try ViewRenderer.write(view, named: "sound-notice-\(name)", width: width)
        }
    }

    /// The Microphone item: on, muted, and with Mic Mute on while one stays open.
    @Test func microphoneItem() throws {
        let sounds = [SampleSound(), SampleSound(), SampleSound { hardware, _ in hardware.refusingInputs = [13] }]
        for sound in sounds.dropFirst() { sound.monitor.toggleMicMute() }
        let options = MenuBarOptions(style: .value, showValue: true, warningEnabled: false, warningThreshold: 0)
        let items = try sounds.map { try #require($0.monitor.menuBarItems.last) }
        let view = HStack(spacing: 14) {
            ForEach(items.indices, id: \.self) { index in
                MenuBarLabel(item: items[index], reading: items[index].reading(), options: options)
            }
        }
        .padding(8).background(Color(nsColor: .windowBackgroundColor))
        try ViewRenderer.write(view, named: "sound-microphone-item", width: 140)
    }

    @Test func combined() throws {
        let summary = SampleSound().monitor.combinedSummary.padding(14)
            .background(Color(nsColor: .windowBackgroundColor))
        try ViewRenderer.write(summary, named: "sound-combined", width: 320)
    }

    /// The rows of Settings that a test can draw; the pages themselves are drawn by the app's tests.
    @Test func options() throws {
        let list = """
            [{"uid":"out-3","name":"AirPods Pro"},{"uid":"out-5","name":"Studio Display"},\
            {"uid":"out-9","name":"Kitchen"},{"uid":"out-1","name":"MacBook Pro Speakers"}]
            """
        let sound = SampleSound(saved: [
            "sound.priority.output.enabled": true, "sound.priority.output.list": Data(list.utf8),
            "sound.lowerOnHeadphonesDisconnect": true, "sound.finerVolumeSteps": true,
        ])
        sound.monitor.preferences.volumeKeysNeedPermission = true
        let page = Form { sound.monitor.settingsSections(in: .options) }.formStyle(.grouped)
        try ViewRenderer.write(page, named: "sound-options", width: 620, height: 820)
    }
}
