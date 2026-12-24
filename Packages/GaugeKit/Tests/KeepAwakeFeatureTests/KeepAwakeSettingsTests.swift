import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import KeepAwakeFeature

/// Pins what Keep Awake adds to its Settings page: its groups on Options, read as VoiceOver reads them.
@Suite(.serialized, .survivesRunLoopStops) @MainActor struct KeepAwakeSettingsTests {
    private static let display = "Keep the display on too"
    private static let limit = "Stop at battery level"
    private static let lid = "Closing the lid still puts the Mac to sleep."

    private func page(_ test: Harness) -> HostedView {
        HostedView(
            Form { test.monitor.settingsSections(in: .options) }.formStyle(.grouped).frame(height: 400), width: 600)
    }

    private func spoken(_ view: HostedView) async throws -> [String] {
        try await view.elements().map(\.spoken)
    }

    /// Both shortcuts are the app's to draw, from ``Feature/shortcuts`` and for the dropdown.
    @Test func everythingIsOnOptions() throws {
        let test = try Harness()
        #expect(test.monitor.settingsView == nil)
        #expect(test.monitor.settingsSections(for: "keepAwake") == nil)
        #expect(test.monitor.settingsSections(in: .options) != nil)
        for tab in [SettingsTab.menuBar, .dropdown, .alerts] {
            #expect(test.monitor.settingsSections(in: tab) == nil)
        }
        #expect(test.monitor.shortcuts.map(\.id) == ["keepAwake.toggle"])
        #expect(test.monitor.shortcuts.map { String(localized: $0.title) } == ["Turn Keep Awake on or off"])
    }

    @Test func aMacWithABatteryHasTheLimitAndTheLidNote() async throws {
        let spoken = try await spoken(page(try Harness()))
        for text in ["While it's on", Self.display, Self.limit, Self.lid] {
            #expect(spoken.contains { $0.contains(text) }, "\(text) in \(spoken)")
        }
        let choices = [10, 20, 30].map { Formatters.percent(Double($0) / 100) }
        let explanation = (choices + ["never"]).formatted(.list(type: .or, width: .narrow)) + "."
        #expect(spoken.contains { $0.contains(explanation) }, "\(spoken)")
    }

    @Test func aMacWithoutABatteryHasOnlyTheDisplaySwitch() async throws {
        let spoken = try await spoken(page(try Harness(battery: nil)))
        #expect(spoken.contains { $0.contains(Self.display) })
        #expect(!spoken.contains { $0.contains(Self.limit) || $0.contains(Self.lid) }, "\(spoken)")
    }

    @Test func theDisplaySwitchIsSavedAndActsAtOnce() async throws {
        let test = try Harness()
        test.model.turnOn(.oneHour)
        #expect(test.sleep.heldKinds == [.system])
        let page = page(test)
        let toggle = try #require(
            try await page.elements().first { $0.role == NSAccessibility.Role.checkBox.rawValue })
        #expect(toggle.text == "0")
        toggle.press()
        #expect(test.preferences.keepsDisplayOn)
        #expect(test.sleep.heldKinds == [.display])
    }

    /// The pop-up offers 1.7.0's choices and shows the saved one.
    @Test func theBatteryLimitShowsTheSavedChoice() async throws {
        let test = try Harness()
        test.preferences.batteryLimit = .thirty
        let popUp = try #require(
            try await page(test).elements().first { $0.role == NSAccessibility.Role.popUpButton.rawValue })
        #expect(popUp.spoken.contains(Formatters.percent(0.3)), "\(popUp.spoken)")
    }

    @Test func choosingABatteryLimitSavesIt() async throws {
        let test = try Harness()
        let view = page(test)
        let popUp = try #require(
            try await view.elements().first { $0.role == NSAccessibility.Role.popUpButton.rawValue })
        let title = Formatters.percent(0.1)
        let observer = NotificationCenter.default.addObserver(
            forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil
        ) { note in
            nonisolated(unsafe) let note = note
            MainActor.assumeIsolated { Self.pick(title, in: note.object as? NSMenu) }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        popUp.press(until: { test.preferences.batteryLimit == .ten })
        #expect(test.preferences.batteryLimit == .ten)
    }

    /// A menu that has just begun tracking takes a choice only once it is up.
    private static func pick(_ title: String, in menu: NSMenu?) {
        guard let found = menu else { return }
        nonisolated(unsafe) let menu = found
        let timer = Timer(timeInterval: 0.1, repeats: false) { _ in
            MainActor.assumeIsolated {
                menu.cancelTrackingWithoutAnimation()
                let index = menu.indexOfItem(withTitle: title)
                if index >= 0 { menu.performActionForItem(at: index) }
            }
        }
        RunLoop.main.add(timer, forMode: .common)
    }

}
