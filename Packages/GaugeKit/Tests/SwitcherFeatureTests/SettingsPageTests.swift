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

    @Test func anAppThatIsGoneIsListedByItsIdentifier() {
        let apps = ChosenApp.sorted(["com.example.gone", "com.apple.finder"])
        #expect(apps.map(\.id) == ["com.example.gone", "com.apple.finder"])
        #expect(apps[0].name == "com.example.gone" && apps[1].name == "Finder")
    }

    /// Each text of the module has to be in its catalog, or it can't be translated.
    @Test func everyTextIsInTheCatalog() throws {
        let folder = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../../Sources/SwitcherFeature").standardized
        let data = try Data(contentsOf: folder.appending(path: "Resources/Localizable.xcstrings"))
        let catalog = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        let keys = Set(try #require(catalog["strings"] as? [String: Any]).keys)
        let files = try #require(FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil))
        var found = 0
        for case let file as URL in files where file.pathExtension == "swift" {
            let source = try String(contentsOf: file, encoding: .utf8)
            // Those with a value in them are left out: how they are stored depends on its type.
            for match in source.matches(of: /"([^"\\\n]+)",\s*bundle: \.(module|switcherFeature)/) {
                #expect(keys.contains(String(match.1)), "\(file.lastPathComponent)")
                found += 1
            }
        }
        #expect(found > 60)
    }
}
