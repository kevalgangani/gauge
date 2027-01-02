import AppKit
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import SwitcherFeature

/// Settings' page, drawn with made-up settings. Set GAUGE_RENDER_DIR to write the
/// images there.
@MainActor
struct SettingsPageTests {
    private let store = TestDefaults()

    @Test(arguments: [ColorScheme.light, .dark], [SwitcherLayout.previews, .icons])
    func renders(scheme: ColorScheme, layout: SwitcherLayout) throws {
        let settings = SwitcherSettings(defaults: store.defaults)
        settings.isEnabled = true
        settings.layout = layout
        settings.appRules = ["com.apple.finder": .never, "com.example.gone": .windowsOnly]
        settings.previewPausedApps = ["com.apple.Safari"]
        if layout == .icons {
            settings.replacesSystemSwitcher = false
            settings.setShortcut(ShortcutSlot.allWindows.standard, for: .apps)
            settings.isAllWindowsEnabled = true
            settings.minimizedPlacement = .end
        }
        let keeper = SystemShortcutKeeper(shortcuts: FakeSystemShortcuts(), defaults: store.defaults)
        let gate = SwitcherGate(keys: FakeKeys(), keeper: keeper) { Conditions() }
        let recorder = ShortcutRecorder(settings: settings, gate: gate) {}
        gate.apply(isEnabled: true, table: ShortcutTable(settings.activeShortcuts), replacesSystemShortcuts: false)
        if layout == .icons {
            gate.conditionsChanged(to: Conditions(hasSecureInput: true))
        } else {
            recorder.begin(.windows, in: nil)
            recorder.record(ShortcutSlot.apps.standard)
            #expect(recorder.conflict == .init(slot: .windows, owner: .apps))
        }
        for tab in SwitcherSettingsTab.allCases {
            let page = Form {
                SwitcherSettingsView(
                    tab: tab, settings: settings, gate: gate, recorder: recorder, permissions: SwitcherPermissions())
            }
            .formStyle(.grouped)
            let size = CGSize(width: 620, height: 700)
            let image = try #require(
                ViewRenderer.image(of: page, width: size.width, height: size.height, isDark: scheme == .dark))
            if scheme == .light {
                try ViewRenderer.write(
                    page, named: "settings-\(layout.rawValue)-\(tab.rawValue)", width: size.width,
                    height: size.height)
            }
            // Every tab has something at its top, and in its second stretch of rows.
            for top in stride(from: CGFloat(0), to: 300, by: 150) {
                let part = CGRect(x: 0, y: top, width: size.width, height: 150)
                #expect(PanelRenderTests.isDrawnOn(image, part, of: size), "\(tab.rawValue) \(top)")
            }
        }
    }

    @Test func everyReasonForStandingAsideIsExplained() {
        let reasons = StandingAside.allCases
        let texts = Set(reasons.map { String(localized: PermissionSettings.explanation(of: $0)) })
        #expect(texts.count == 4 && !texts.contains(""))
    }

    /// By the name macOS has for it, or nobody finds it there.
    @Test func theMissingPermissionIsCalledWhatSystemSettingsCallsIt() {
        let text = String(localized: PermissionSettings.explanation(of: .needsAccessibility))
        #expect(text.hasPrefix("The switcher can't work without \(String(localized: AccessibilityList.name))."))
        let refused = String(localized: PermissionSettings.explanation(of: .keysRefused))
        #expect(refused.hasSuffix("Try turning \(String(localized: AccessibilityList.name)) off and on again."))
    }

    @Test func anAppThatIsGoneIsListedByItsIdentifier() {
        let apps = ChosenApp.sorted(["com.example.gone", "com.apple.finder"])
        #expect(apps.map(\.id) == ["com.example.gone", "com.apple.finder"])
        #expect(apps[0].name == "com.example.gone" && apps[1].name == "Finder")
    }

    /// Named as in every other list of apps: without ".app", also when Finder shows it.
    @Test func aChosenAppHasTheNameGaugeGivesItElsewhere() {
        let apps = ChosenApp.sorted(["b", "gone", "a"], from: NamedApplications(names: ["a": "Alpha", "b": "Beta"]))
        #expect(apps.map(\.name) == ["Alpha", "Beta", "gone"])
    }
}

/// Finds the apps it has names for.
private struct NamedApplications: ApplicationResolving {
    let names: [String: String]

    func application(bundleID: String) -> ResolvedApplication? {
        names[bundleID].map {
            ResolvedApplication(id: bundleID, name: $0, url: URL(filePath: "/Applications/\($0).app"), icon: NSImage())
        }
    }

    func bundleID(ofAppAt url: URL) -> String? { nil }
    func open(_ app: ResolvedApplication) {}
}
