import AppKit
import Foundation
import GaugeCore
import GaugeTestSupport
import GaugeUI
import HistoryKit
import SwiftUI
import Testing

@testable import Gauge

/// Pins how Settings shows a tool, which isn't a module: its rows, without a header card above them.
///
/// Serialized because every test shares one stable defaults suite, cleared in `init` and `deinit`.
@MainActor
@Suite(.serialized)
final class AppSwitcherPageTests {
    private let defaults: UserDefaults

    init() throws {
        defaults = try #require(UserDefaults(suiteName: Self.suiteName))
        defaults.removePersistentDomain(forName: Self.suiteName)
    }

    isolated deinit {
        defaults.removePersistentDomain(forName: Self.suiteName)
    }

    private nonisolated static let suiteName = "test.gauge.AppSwitcherPageTests"

    @Test func thePageStartsWithTheToolsOwnRows() async throws {
        let settings = SettingsStore(defaults: defaults)
        let sampler = Sampler()
        let controller = StatusBarController(
            features: [], settings: settings, sampler: sampler, activator: CombinedQuietActivator())
        let model = SettingsModel(
            features: [], settings: settings, sampler: sampler, controller: controller,
            historyRecorder: HistoryRecorder(sources: [], isEnabled: false) { nil })
        model.destination = .appSwitcher
        let hotkeys = DropdownHotkeys(featureIDs: [], store: MemoryHotkeyStore(), setActions: { _ in })
        let updates = UpdatesModel(updater: FakeUpdater(), isConfigured: false, appVersion: "1")
        let welcome = WelcomeWindowController {
            WelcomeModel(settingsModel: model, settings: settings, loginItem: SystemLoginItem())
        }
        let page = HostedView(
            SettingsView(model: model, appSwitcher: OneRowTool())
                .environment(hotkeys).environment(updates).environment(welcome)
                .environment(AlertPermission(provider: FakeAlertNotifier())),
            width: 900)
        let texts = try await page.elements().map(\.spoken)
        #expect(texts.contains("A row of the tool"))
        #expect(!texts.contains { $0.contains("Switch between apps and windows") })
    }
}

/// A tool with one tab that has one row.
@MainActor
private final class OneRowTool: SettingsTool {
    var isEnabled = false
    var tabs: [SettingsToolTab] {
        let rows = AnyView(Section { Text(verbatim: "A row of the tool") })
        return [SettingsToolTab(id: "one", title: "One", content: rows)]
    }
    func apply() {}
}
