import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import SoundFeature

/// Pins what Sound adds to its Settings page and where, and that each option still reads and writes
/// what 1.7.0 saved.
@Suite(.serialized, .survivesRunLoopStops) @MainActor struct SoundSettingsTests {
    private func page(_ rows: some View) -> HostedView {
        HostedView(Form { rows }.formStyle(.grouped).frame(height: 900), width: 620)
    }

    private func options(_ sound: SampleSound) -> HostedView { page(sound.monitor.settingsSections(in: .options)) }

    private func contents(_ sound: SampleSound) -> HostedView {
        page(Section { sound.monitor.settingsRows(in: .dropdownContents) })
    }

    private func texts(_ page: HostedView) async throws -> [String] {
        try await page.elements().flatMap { [$0.label, $0.text] }.filter { !$0.isEmpty }
    }

    private func switches(_ page: HostedView) async throws -> [AccessibilityElement] {
        try await page.elements().filter { $0.role == NSAccessibility.Role.checkBox.rawValue }
    }

    private func isInOrder(_ wanted: [String], _ texts: [String]) -> Bool {
        let places = wanted.map { texts.firstIndex(of: $0) }
        return !places.contains(nil) && places.compactMap(\.self) == places.compactMap(\.self).sorted()
    }

    // MARK: Places

    /// 1.7.0 showed them twice, once for each item.
    @Test func everyOptionHasOnePlace() {
        let monitor = SampleSound().monitor
        #expect(monitor.settingsRows(in: .dropdownContents) != nil)
        #expect(monitor.settingsSections(in: .options) != nil)
        #expect([SettingsTab.menuBar, .dropdown, .alerts].allSatisfy { monitor.settingsSections(in: $0) == nil })
        #expect(monitor.shortcuts.map(\.id) == ["sound.nextOutput", "sound.micMute"])
        #expect(monitor.shortcuts.allSatisfy { monitor.settingsRows(in: .shortcut(id: $0.id)) != nil })
        #expect(monitor.menuBarItems.allSatisfy { monitor.settingsRows(in: .itemOptions(itemID: $0.id)) == nil })
    }

    @Test func theOptionsAreInTheDesignsOrder() async throws {
        let texts = try await texts(options(SampleSound()))
        #expect(
            isInOrder(
                [
                    "Output priority", "Microphone priority", "Volume", "Finer volume key steps",
                    "Lower volume when headphones disconnect", "Play sound effects through",
                ], texts), "\(texts)")
        #expect(texts.filter { $0 == "Choose by priority" }.count >= 2)
        #expect(texts.filter { $0 == "The first output in the list that is connected is used." }.count == 1)
        #expect(texts.filter { $0 == "The first microphone in the list that is connected is used." }.count == 1)
    }

    /// Without an item in the menu bar nothing has read the devices when the page opens.
    @Test func thePageKnowsTheDevicesOfAModuleThatIsNotRunning() async throws {
        let sound = SampleSound(isRunning: false)
        #expect(!sound.monitor.model.hasRead && sound.monitor.microphone.inputs.isEmpty)
        let page = options(sound)
        #expect(try await texts(page).contains("MacBook Pro Speakers"))
        sound.monitor.inputPriority.isEnabled = true
        #expect(try await texts(page).contains("MacBook Pro Microphone"))
    }

    // MARK: Volume

    @Test func whatWasSavedBy170IsShown() async throws {
        let sound = SampleSound(saved: [
            "sound.lowerOnHeadphonesDisconnect": true, "sound.disconnectVolume": 0.4, "sound.finerVolumeSteps": true,
            "sound.cycleOutputs": ["out-1"], "sound.micMute.callAppsUnmute": true, "sound.apps.hideInactive": true,
        ])
        let preferences = sound.monitor.preferences
        #expect(preferences.lowersOnHeadphonesDisconnect && preferences.finerVolumeSteps)
        #expect(preferences.disconnectVolume == 0.4 && preferences.cycleOutputs == ["out-1"])
        let page = options(sound)
        let slider = try #require(try await page.element("Lower to"))
        #expect(slider.spokenValue == "40%")
        slider.increment()
        #expect(abs((sound.defaults.object(forKey: "sound.disconnectVolume") as? Double ?? 0) - 0.45) < 0.001)
    }

    @Test func theVolumeSwitchesSaveTheirOptions() async throws {
        let sound = SampleSound()
        let page = options(sound)
        #expect(try await page.element("Lower to") == nil)
        // The two of the priority lists, then these.
        let switches = try await switches(page)
        try #require(switches.count == 4)
        switches[2].press { sound.volumeKeyChanges == 1 }
        #expect(sound.defaults.object(forKey: "sound.finerVolumeSteps") as? Bool == true)
        switches[3].press { sound.monitor.preferences.lowersOnHeadphonesDisconnect }
        #expect(sound.defaults.object(forKey: "sound.lowerOnHeadphonesDisconnect") as? Bool == true)
        #expect(try await page.element("Lower to")?.spokenValue == "25%")
    }

    /// Only while macOS doesn't let Gauge change the keys.
    @Test func aMissingPermissionIsExplained() async throws {
        let sound = SampleSound(saved: ["sound.finerVolumeSteps": true])
        let text = "Allow Gauge under \(String(localized: AccessibilityList.name)), then turn this off and on again."
        #expect(try await !texts(options(sound)).contains(text))
        sound.monitor.preferences.volumeKeysNeedPermission = true
        let shown = try await texts(options(sound))
        #expect(shown.contains(text) && shown.contains("Open \(String(localized: AccessibilityList.name)) Settings"))
    }

    @Test func soundEffectsNameTheirOutput() async throws {
        let sound = SampleSound()
        let page = options(sound)
        #expect(try await texts(page).contains("MacBook Pro Speakers"))
        sound.monitor.model.selectSoundEffects(SampleSound.display)
        #expect(try await texts(page).contains("Studio Display"))
    }

    // MARK: Priority

    private static let list = """
        [{"uid":"out-3","name":"AirPods Pro","isVirtual":false},{"uid":"out-9","name":"Kitchen","isVirtual":false},\
        {"uid":"out-1","name":"MacBook Pro Speakers","isVirtual":false}]
        """

    @Test func aPriorityListIsShownMovedAndCleared() async throws {
        let sound = SampleSound(saved: [
            "sound.priority.output.enabled": true, "sound.priority.output.list": Data(Self.list.utf8),
        ])
        let page = options(sound)
        let shown = try await texts(page)
        #expect(
            isInOrder(["AirPods Pro", "In use", "Kitchen", "Not connected", "MacBook Pro Speakers"], shown), "\(shown)")
        let entries = { sound.monitor.outputPriority.entries.map(\.uid) }
        // The Studio Display was connected at launch and new to the list.
        #expect(entries() == ["out-3", "out-9", "out-1", "out-5"])

        let kitchen = try #require(try await page.elements().first { $0.label == "Kitchen" && !$0.actionNames.isEmpty })
        #expect(kitchen.actionNames == ["Move Up", "Move Down", "Remove"])
        #expect(kitchen.perform("Move Up"))
        #expect(entries() == ["out-9", "out-3", "out-1", "out-5"])
        // One that is connected would come back at once, so it can't be removed.
        let speakers = try #require(
            try await page.elements().first { $0.label == "MacBook Pro Speakers" && !$0.actionNames.isEmpty })
        #expect(speakers.actionNames == ["Move Up", "Move Down"])
        try #require(try await page.element("Remove Kitchen")).press { entries().count == 3 }
        #expect(entries() == ["out-3", "out-1", "out-5"])
    }

    @Test func aPriorityListStartsWithTheSwitch() async throws {
        let sound = SampleSound()
        let page = options(sound)
        #expect(try await !texts(page).contains("In use"))
        try #require(try await switches(page).dropFirst().first).press { sound.monitor.inputPriority.isEnabled }
        #expect(sound.defaults.object(forKey: "sound.priority.input.enabled") as? Bool == true)
        #expect(sound.monitor.inputPriority.entries.map(\.uid) == ["in-10", "in-13"])
        #expect(try await texts(page).contains("In use"))
    }

    // MARK: Shortcuts

    @Test func nextOutputListsWhatItMovesBetween() async throws {
        let sound = SampleSound(saved: ["sound.cycleOutputs": ["out-1"]])
        let page = page(Section { sound.monitor.settingsRows(in: .shortcut(id: "sound.nextOutput")) })
        #expect(
            isInOrder(
                [
                    "It moves between", "With none ticked, it moves between every output.", "AirPods Pro",
                    "MacBook Pro Speakers", "Studio Display",
                ], try await texts(page)))
        let boxes = try await switches(page)
        #expect(boxes.map(\.text) == ["0", "1", "0"])
        try #require(boxes.count == 3)
        boxes[2].press { sound.monitor.preferences.cycleOutputs.count == 2 }
        #expect(sound.defaults.stringArray(forKey: "sound.cycleOutputs") == ["out-1", "out-5"])
        boxes[1].press { sound.monitor.preferences.cycleOutputs.count == 1 }
        #expect(sound.defaults.stringArray(forKey: "sound.cycleOutputs") == ["out-5"])
    }

    @Test func callAppsMayTurnOffMicMute() async throws {
        let sound = SampleSound()
        let page = page(Section { sound.monitor.settingsRows(in: .shortcut(id: "sound.micMute")) })
        #expect(try await texts(page).contains("Let call apps turn off Mic Mute"))
        try #require(try await switches(page).first).press { sound.monitor.microphone.allowsCallAppsToUnmute }
        #expect(sound.defaults.object(forKey: "sound.micMute.callAppsUnmute") as? Bool == true)
    }

    // MARK: The dropdown's contents

    @Test func appsThatArentPlayingCanBeHidden() async throws {
        let sound = SampleSound(saved: ["sound.apps.settings": Data("{}".utf8)])
        let page = contents(sound)
        let texts = try await texts(page)
        #expect(texts.contains("Hide apps that aren't playing"))
        #expect(texts.contains("Pinned apps and apps you changed stay listed."))
        try #require(try await switches(page).first).press { sound.monitor.appAudio.hidesInactiveApps }
        #expect(sound.defaults.object(forKey: "sound.apps.hideInactive") as? Bool == true)
        #expect(sound.monitor.appAudio.apps.map(\.name) == ["Music", "Safari"])
    }

    @Test func aHiddenAppIsShownAgain() async throws {
        let sound = SampleSound(saved: ["sound.apps.hidden": ["com.apple.FaceTime": "FaceTime"]])
        let page = contents(sound)
        let texts = try await texts(page)
        #expect(isInOrder(["FaceTime is hidden", "Hidden apps play as usual."], texts), "\(texts)")
        try #require(try await page.elements().first { $0.isButton && $0.label == "Show FaceTime" })
            .press { sound.monitor.appAudio.hiddenApps.isEmpty }
        #expect(sound.monitor.appAudio.hiddenApps.isEmpty)
        #expect(sound.defaults.dictionary(forKey: "sound.apps.hidden")?.isEmpty == true)
    }

    /// As in 1.7.0, so people know where hidden apps would be.
    @Test func withoutHiddenAppsItSaysNone() async throws {
        let texts = try await texts(contents(SampleSound()))
        #expect(isInOrder(["Hidden apps", "None"], texts), "\(texts)")
    }

    @Test func anOlderMacOSHasNoOptionsForApps() {
        let sound = SampleSound { _, apps in apps.isSupported = false }
        #expect(sound.monitor.settingsRows(in: .dropdownContents) == nil)
    }

    // MARK: Texts

    /// Each text of the module has to be in its catalog, with a word for translators.
    @Test func everyTextIsInTheCatalog() throws {
        let folder = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../Sources/SoundFeature").standardized
        let data = try Data(contentsOf: folder.appending(path: "Resources/Localizable.xcstrings"))
        let catalog = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let strings = try #require(catalog["strings"] as? [String: [String: Any]])
        let files = try #require(FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil))
        var found = 0
        for case let file as URL in files where file.pathExtension == "swift" {
            let source = try String(contentsOf: file, encoding: .utf8)
            // A value in a text is stored as %@; every one of this module is a text.
            for match in source.matches(of: /"([^"\n]+)"(?:\s*: "([^"\n]+)")?,\s*bundle: \.(module|soundFeature)/) {
                for text in [match.1, match.2].compactMap(\.self) {
                    let key = String(text).replacing(
                        /\\\((?:[^()]|\((?:[^()]|\([^()]*\))*\))*\)/, with: "%@")
                    #expect(strings[key] != nil, "\(file.lastPathComponent): \(key)")
                    found += 1
                }
            }
        }
        #expect(found > 60)
        for (key, entry) in strings {
            #expect(entry["comment"] is String, "\(key) has no comment")
        }
    }
}
