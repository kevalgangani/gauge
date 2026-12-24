import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import HistoryKit
import SwiftUI
import Testing

@testable import Gauge

/// The Settings pages that belong to no module, with settings, shortcuts, updates and a login item of
/// their own.
@MainActor
final class AppPageBench {
    let settings: SettingsStore
    let model: SettingsModel
    let hotkeyStore = MemoryHotkeyStore()
    let loginItem = FakeLoginItem()
    let updater = FakeUpdater()
    private(set) lazy var hotkeys = DropdownHotkeys(
        featureIDs: model.features.map(\.featureID), shortcuts: model.features.flatMap(\.shortcuts),
        store: hotkeyStore, setActions: { _ in })
    /// Shows its window on no screen.
    private(set) lazy var welcome = WelcomeWindowController(
        makeModel: { [model, settings, loginItem] in
            WelcomeModel(settingsModel: model, settings: settings, loginItem: loginItem)
        }, bringToFront: { [weak self] in self?.welcomeWindow = $0 })
    private(set) var welcomeWindow: NSWindow?
    private let store = TestDefaults()

    /// With `history` it is recorded there; without, not at all.
    init(_ features: [any Feature], history: (any HistoryStoring)? = nil) {
        settings = SettingsStore(defaults: store.defaults)
        let sampler = Sampler()
        let controller = StatusBarController(
            features: features, settings: settings, sampler: sampler, activator: CombinedQuietActivator())
        model = SettingsModel(
            features: features, settings: settings, sampler: sampler, controller: controller,
            historyRecorder: HistoryRecorder(sources: [], isEnabled: history != nil) { history })
    }

    isolated deinit { store.cleanUp() }

    /// What is saved under `key`.
    func saved(_ key: String) -> Any? { store.defaults.object(forKey: key) }

    var general: HostedView { host(GeneralSettingsPane(model: model, loginItem: loginItem)) }

    /// `page` as wide as its place in the Settings window.
    func host(_ page: some View, width: CGFloat = 686) -> HostedView {
        HostedView(
            page.environment(hotkeys).environment(welcome)
                .environment(UpdatesModel(updater: updater, isConfigured: true, appVersion: "1.7.0")),
            width: width)
    }
}

enum CPUPageID: CombinedTestID {
    static let id: FeatureID = "cpu"
}

enum MemoryPageID: CombinedTestID {
    static let id: FeatureID = "memory"
}

enum SoundPageID: CombinedTestID {
    static let id: FeatureID = "sound"
}

extension HostedView {
    /// Every element of a page with segmented controls. ``elements()`` waits ten seconds on one: a
    /// control's value is an object that is a new one at each look, so it never finds the same twice.
    func pageElements() async throws -> [AccessibilityElement] {
        var last: [String] = []
        return try await elements { found in
            let now = found.map { element in
                let isControl = element.role == NSAccessibility.Role.radioGroup.rawValue
                return "\(element.role) \(isControl ? element.label : element.spoken) \(element.frame)"
            }
            defer { last = now }
            return !now.isEmpty && now == last
        }
    }

    /// The first of them whose label starts with `label`.
    func pageElement(_ label: String) async throws -> AccessibilityElement? {
        try await pageElements().first { $0.label.hasPrefix(label) }
    }
}
