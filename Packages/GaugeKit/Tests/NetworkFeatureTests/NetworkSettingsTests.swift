import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import NetworkFeature

@Suite(.serialized, .survivesRunLoopStops) @MainActor struct NetworkSettingsTests {
    private let network = MadeUpNetwork()

    /// The window of the rows last read, kept while their elements are used.
    @MainActor private final class Shown { var view: HostedView? }
    private let shown = Shown()

    private func elements(_ rows: AnyView?) async throws -> [AccessibilityElement] {
        let view = HostedView(form: try #require(rows))
        shown.view = view
        return try await view.elements()
    }

    private func options() async throws -> [AccessibilityElement] {
        try await elements(network.monitor.settingsSections(in: .options))
    }

    private func contents() async throws -> [AccessibilityElement] {
        try await elements(network.monitor.settingsRows(in: .dropdownContents))
    }

    private func texts(_ elements: [AccessibilityElement]) -> String {
        elements.map(\.spoken).joined(separator: "\n")
    }

    @Test func nothingStaysInTheOldPlaces() {
        defer { network.store.cleanUp() }
        #expect(network.monitor.settingsView == nil)
        #expect(network.monitor.settingsView(for: "network") == nil)
        #expect(network.monitor.settingsSections(in: .menuBar) == nil)
        #expect(network.monitor.settingsSections(in: .dropdown) == nil)
        #expect(network.monitor.settingsRows(in: .itemOptions(itemID: "network")) == nil)
    }

    @Test func theOptionsTabHasSpeedsAndAddresses() async throws {
        defer { network.store.cleanUp() }
        let texts = texts(try await options())
        for part in [
            "Speeds", "Count speed on", "Units", "Decimal places", "Addresses", "Show public IP address",
            "Show Wi-Fi network name",
        ] {
            #expect(texts.contains(part), "\(part): \(texts)")
        }
        #expect(!texts.contains("BSD"))
    }

    @Test func theDropdownContentsAreTheGraphGroupingAndAdapters() async throws {
        defer { network.store.cleanUp() }
        let texts = texts(try await contents())
        for part in ["Graph", "Centred", "Overlaid", "Group by app", "Show adapters that aren't connected"] {
            #expect(texts.contains(part), "\(part): \(texts)")
        }
        #expect(!texts.contains("Top processes"))
    }

    /// A form names its switches beside them: the first switch after the name is its own.
    private func switchNamed(_ name: String, in elements: [AccessibilityElement]) throws -> AccessibilityElement {
        let start = try #require(elements.firstIndex { $0.text == name }, "\(texts(elements))")
        return try #require(elements[start...].first { $0.role == NSAccessibility.Role.checkBox.rawValue })
    }

    @Test func thePublicAddressAndNameSwitchesWriteTheirKeys() async throws {
        defer { network.store.cleanUp() }
        for (label, key) in [
            ("Show public IP address", "network.showPublicAddress"),
            ("Show Wi-Fi network name", "network.showWiFiName"),
        ] {
            let rows = try await options()
            let row = try switchNamed(label, in: rows)
            inOwnRunLoop({ row.press() }, until: { network.store.defaults.bool(forKey: key) })
            #expect(network.store.defaults.bool(forKey: key))
        }
    }

    @Test func theContentsSwitchesWriteTheirKeys() async throws {
        defer { network.store.cleanUp() }
        for (label, key) in [
            ("Group by app", "network.groupsProcesses"),
            ("Show adapters that aren't connected", "network.showInactiveAdapters"),
        ] {
            let rows = try await contents()
            let row = try switchNamed(label, in: rows)
            inOwnRunLoop(
                { row.press() }, until: { network.store.defaults.object(forKey: key) as? Bool == false })
            #expect(network.store.defaults.object(forKey: key) as? Bool == false)
        }
    }

    /// What 1.7.0 saved in its two options, and the one choice it reads as.
    struct Saved: Sendable {
        let addsAll: Bool?
        let interface: String?
        let expected: SpeedScope
    }

    /// 1.7.0 saved "Add up all interfaces" and "Primary interface" apart.
    @Test(arguments: [
        Saved(addsAll: nil, interface: nil, expected: .all),
        Saved(addsAll: true, interface: "en7", expected: .all),
        Saved(addsAll: false, interface: nil, expected: .automatic),
        Saved(addsAll: false, interface: "", expected: .automatic),
        Saved(addsAll: false, interface: "en7", expected: .adapter("en7")),
    ])
    func countSpeedOnReadsBothOldKeys(saved: Saved) {
        let store = TestDefaults()
        defer {
            store.cleanUp()
            network.store.cleanUp()
        }
        if let addsAll = saved.addsAll { store.defaults.set(addsAll, forKey: "network.rateAllInterfaces") }
        if let interface = saved.interface { store.defaults.set(interface, forKey: "network.rateInterface") }
        #expect(NetworkPreferences(defaults: store.defaults).speedScope == saved.expected)
    }

    @Test func choosingWhatToCountWritesBothKeys() {
        defer { network.store.cleanUp() }
        let preferences = network.preferences
        let defaults = network.store.defaults
        preferences.speedScope = .adapter("en7")
        #expect(defaults.object(forKey: "network.rateAllInterfaces") as? Bool == false)
        #expect(defaults.string(forKey: "network.rateInterface") == "en7")
        preferences.speedScope = .all
        #expect(defaults.object(forKey: "network.rateAllInterfaces") as? Bool == true)
        // As in 1.7.0, adding all up doesn't forget the chosen adapter.
        #expect(defaults.string(forKey: "network.rateInterface") == "en7")
        preferences.speedScope = .automatic
        #expect(defaults.object(forKey: "network.rateAllInterfaces") as? Bool == false)
        #expect(defaults.string(forKey: "network.rateInterface") == "")
    }

    @Test func theMenuSaysWhatIsCounted() async throws {
        defer { network.store.cleanUp() }
        network.preferences.speedScope = .automatic
        let popUp = try #require(
            try await options().first { $0.role == NSAccessibility.Role.popUpButton.rawValue })
        #expect(popUp.text == "Automatic", "\(popUp.spoken)")
    }

    @Test func aSavedBSDNamesChoiceIsLeftAlone() {
        defer { network.store.cleanUp() }
        network.store.defaults.set(true, forKey: "network.showBSDNames")
        _ = NetworkPreferences(defaults: network.store.defaults)
        #expect(network.store.defaults.object(forKey: "network.showBSDNames") as? Bool == true)
    }

    @Test func theLocationNoteShowsOnlyWhenNeeded() async throws {
        defer { network.store.cleanUp() }
        let location = FakeLocationAccess()
        location.isDenied = true
        let view = NetworkOptionsView(preferences: network.preferences, locationAccess: location, ports: [])
        #expect(!texts(try await elements(AnyView(view))).contains("Open Privacy Settings"))
        #expect(location.deniedReads == 0)
        network.preferences.showWiFiName = true
        #expect(texts(try await elements(AnyView(view))).contains("Open Privacy Settings"))
    }

    /// Opens the pop-up button reading `current` and picks `title` from its menu, which is there
    /// for a moment.
    private func choose(_ title: String, insteadOf current: String, until tookEffect: () -> Bool) async throws {
        let found = try await options()
        let button = try #require(
            found.first { $0.role == NSAccessibility.Role.popUpButton.rawValue && $0.text == current },
            "\(texts(found))")
        let observer = NotificationCenter.default.addObserver(
            forName: NSMenu.didBeginTrackingNotification, object: nil, queue: nil
        ) { note in
            nonisolated(unsafe) let note = note
            MainActor.assumeIsolated { Self.pick(title, in: note.object as? NSMenu) }
        }
        defer { NotificationCenter.default.removeObserver(observer) }
        button.press(until: tookEffect)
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

    @Test func countSpeedOnAndUnitsWriteWhatIsChosen() async throws {
        defer { network.store.cleanUp() }
        let defaults = network.store.defaults
        try await choose("Automatic", insteadOf: "All adapters") {
            defaults.object(forKey: "network.rateAllInterfaces") != nil
        }
        #expect(defaults.object(forKey: "network.rateAllInterfaces") as? Bool == false)
        #expect(defaults.string(forKey: "network.rateInterface") == "")
        network.preferences.speedScope = .all
        try await choose("Mbps", insteadOf: "Automatic") { defaults.string(forKey: "network.rateUnit") != nil }
        #expect(defaults.string(forKey: "network.rateUnit") == "megabits")
    }

    private func segment(_ name: String, in elements: [AccessibilityElement]) throws -> AccessibilityElement {
        try #require(
            elements.first { $0.role == NSAccessibility.Role.radioButton.rawValue && $0.label == name },
            "\(texts(elements))")
    }

    @Test func decimalPlacesAndTheGraphWriteWhatIsChosen() async throws {
        defer { network.store.cleanUp() }
        let defaults = network.store.defaults
        let two = try segment("2", in: try await options())
        inOwnRunLoop({ two.press() }, until: { defaults.object(forKey: "network.rateDecimals") != nil })
        #expect(defaults.object(forKey: "network.rateDecimals") as? Int == 2)
        let overlaid = try segment("Overlaid", in: try await contents())
        inOwnRunLoop({ overlaid.press() }, until: { defaults.string(forKey: "network.graphLayout") != nil })
        #expect(defaults.string(forKey: "network.graphLayout") == "overlaid")
    }
}
