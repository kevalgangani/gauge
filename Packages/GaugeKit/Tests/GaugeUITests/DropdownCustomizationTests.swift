import AppKit
import GaugeCore
import SwiftUI
import Testing

@testable import GaugeUI

/// Finds a fixed set of apps and records which were opened.
@MainActor final class FakeApplications: ApplicationResolving {
    var installed: [String: String]
    private(set) var opened: [String] = []

    init(installed: [String: String]) {
        self.installed = installed
    }

    func application(bundleID: String) -> ResolvedApplication? {
        installed[bundleID].map {
            ResolvedApplication(
                id: bundleID, name: $0, url: URL(filePath: "/Applications/\($0).app"), icon: NSImage())
        }
    }

    func bundleID(ofAppAt url: URL) -> String? {
        installed.first { "/Applications/\($0.value).app" == url.path(percentEncoded: false) }?.key
    }

    func open(_ app: ResolvedApplication) { opened.append(app.id) }
}

@Suite @MainActor struct DropdownCustomizationTests {
    private static let user = DropdownColorWell(id: "user", title: "User", defaultColor: .blue)
    private static let sections = [
        DropdownSection(id: "graph", title: "Graph"), DropdownSection(id: "cores", title: "Cores"),
        DropdownSection.apps,
    ]

    private func make(_ defaults: UserDefaults, apps: [String] = ["com.apple.ActivityMonitor"])
        -> DropdownCustomization
    {
        DropdownCustomization(
            featureID: "cpu", sections: Self.sections, colorWells: [Self.user, .sectionTitles], defaultApps: apps,
            settings: SettingsStore(defaults: defaults), present: { [] })
    }

    @Test func defaultsShowEverySectionAndTheDefaultApps() throws {
        let (d, _) = try testDefaults()
        let c = make(d)
        #expect(c.visibleSectionIDs == ["graph", "cores", "apps"])
        #expect(String(localized: DropdownSection.apps.title) == "App shortcuts")
        #expect(c.apps == ["com.apple.ActivityMonitor"])
        #expect(c.isStandard)
        #expect(c.palette.override("user") == nil)
    }

    /// The keys saved for the CPU dropdown, without their common prefix.
    private func savedKeys(_ store: TestDefaults) -> Set<String> {
        let saved = store.defaults.persistentDomain(forName: store.name) ?? [:]
        return Set(saved.keys.map { $0.replacing("dropdown.cpu.", with: "") })
    }

    @Test func eachChangeIsSavedAtOnceUnderItsOwnKeys() throws {
        let store = TestDefaults()
        let c = make(store.defaults)
        let red = RGBAColor(red: 1, green: 0, blue: 0)
        c.setColor(red, wellID: "user")
        #expect(c.palette.color(Self.user).rgbaColor == red)
        #expect(savedKeys(store) == ["color.user"])
        c.setOrder(["cores", "graph", "apps"])
        #expect(c.visibleSectionIDs == ["cores", "graph", "apps"])
        // The default apps aren't saved as if the user had chosen them.
        #expect(savedKeys(store) == ["color.user", "sections", "hidden"])
        c.setApps(["com.b", "com.a", "com.b"])
        #expect(c.apps == ["com.b", "com.a"])
        c.setColor(nil, wellID: "user")
        #expect(savedKeys(store) == ["sections", "hidden", "apps"])
        let reread = make(store.defaults)
        #expect(reread.visibleSectionIDs == ["cores", "graph", "apps"] && reread.apps == ["com.b", "com.a"])
    }

    /// Moving a section must not show one that is hidden, by the user or by default.
    @Test func reorderingKeepsWhatIsHidden() throws {
        let (d, _) = try testDefaults()
        let c = DropdownCustomization(
            featureID: "cpu",
            sections: Self.sections + [DropdownSection(id: "gpu", title: "GPU", isShownByDefault: false)],
            colorWells: [], settings: SettingsStore(defaults: d), present: { [] })
        c.setShown(false, sectionID: "cores")
        c.setOrder(["gpu", "cores", "graph"])
        #expect(c.sectionStates.map(\.id) == ["gpu", "cores", "graph", "apps"])
        #expect(c.visibleSectionIDs == ["graph", "apps"])
    }

    @Test func resettingForgetsEverything() throws {
        let store = TestDefaults()
        let sections = [
            DropdownSection(id: "graph", title: "Graph"),
            DropdownSection(id: "disks", title: "Disks", isShownByDefault: false, visibilityKey: "cpu.showDisks"),
        ]
        let c = DropdownCustomization(
            featureID: "cpu", sections: sections, colorWells: [Self.user], defaultApps: ["com.a"],
            settings: SettingsStore(defaults: store.defaults), present: { [] })
        c.setShown(false, sectionID: "graph")
        c.setShown(true, sectionID: "disks")
        c.setOrder(["disks", "graph"])
        c.setColor(RGBAColor(red: 1, green: 0, blue: 0), wellID: "user")
        c.setApps([])
        #expect(!c.isStandard && c.visibleSectionIDs == ["disks"])
        c.resetToStandard()
        #expect(c.isStandard && c.visibleSectionIDs == ["graph"] && c.apps == ["com.a"])
        #expect(savedKeys(store).isEmpty)
    }

    @Test func onlyAppsInAnApplicationsFolderAreAddedOnce() throws {
        let (d, _) = try testDefaults()
        let fake = FakeApplications(installed: ["com.example.Mail": "Mail", "com.apple.ActivityMonitor": "AM"])
        let c = make(d)
        let mail = URL(filePath: "/Applications/Mail.app")
        c.addApps(
            at: [
                mail, mail, URL(filePath: "/Applications/Unknown.app"), URL(filePath: "/Applications/AM.app"),
                URL(filePath: "/Applications/../tmp/Mail.app"), URL(filePath: "/Users/someone/Mail.app"),
            ], resolver: fake)
        #expect(c.apps == ["com.apple.ActivityMonitor", "com.example.Mail"])
        #expect(make(d).apps == c.apps)
    }

    /// Choosing only what is there already isn't a choice of the user's to save.
    @Test func addingAnAppThatIsThereSavesNothing() throws {
        let store = TestDefaults()
        let fake = FakeApplications(installed: ["com.apple.ActivityMonitor": "AM"])
        make(store.defaults).addApps(at: [URL(filePath: "/Applications/AM.app")], resolver: fake)
        #expect(savedKeys(store).isEmpty)
    }

    @Test func aWellWithoutAnOverrideUsesItsDefault() {
        let palette = DropdownPalette(overrides: ["user": RGBAColor(red: 0, green: 1, blue: 0)])
        #expect(palette.color(Self.user).rgbaColor == RGBAColor(red: 0, green: 1, blue: 0))
        #expect(palette.color(.sectionTitles) == .secondary)
        #expect(palette.override(DropdownColorWell.sectionTitlesID) == nil)
    }

    @Test func setShownSavesOneSectionAndKeepsTheOrder() throws {
        let (d, _) = try testDefaults()
        let c = make(d)
        c.setShown(false, sectionID: "cores")
        #expect(c.visibleSectionIDs == ["graph", "apps"])
        #expect(make(d).isShown("cores") == false)
    }

    @Test func aSectionHasContentWhileItIsShownAndHasSomethingInIt() throws {
        let (d, _) = try testDefaults()
        let customization = DropdownCustomization(
            featureID: "cpu", sections: Self.sections, colorWells: [], settings: SettingsStore(defaults: d),
            present: { ["graph"] })
        #expect(customization.hasContent("graph"))
        #expect(!customization.hasContent("cores"))
        customization.setShown(false, sectionID: "graph")
        #expect(!customization.hasContent("graph"))
    }

    /// For a feature that reads something only while its section shows. A colour is no reason to.
    @Test func itSaysWhenTheSectionsChange() throws {
        let customization = make(try testDefaults().0)
        var shown: [[String]] = []
        customization.onSectionsChange = { shown.append(customization.visibleSectionIDs) }
        customization.setShown(false, sectionID: "cores")
        customization.setShown(false, sectionID: "cores")
        customization.setOrder(["cores", "graph"])
        customization.setColor(RGBAColor(hex: "#FF00FFFF"), wellID: "user")
        customization.resetToStandard()
        #expect(shown == [["graph", "apps"], ["graph", "apps"], ["graph", "cores", "apps"]])
    }

    @Test func appsRowListsOnlyInstalledAppsInOrder() {
        let fake = FakeApplications(installed: ["com.b": "Bee", "com.a": "Ay"])
        let apps = fake.applications(["com.a", "com.missing", "com.b"])
        #expect(apps.map(\.id) == ["com.a", "com.b"])
        #expect(apps.map(\.name) == ["Ay", "Bee"])
    }

    @Test func appsRowOpensTheClickedApp() {
        let fake = FakeApplications(installed: ["com.a": "Ay"])
        let app = fake.applications(["com.a"])[0]
        fake.open(app)
        #expect(fake.opened == ["com.a"])
    }

    @Test func workspaceFindsActivityMonitorWithItsName() throws {
        let app = try #require(WorkspaceApplications().application(bundleID: "com.apple.ActivityMonitor"))
        #expect(app.name == "Activity Monitor")
        #expect(WorkspaceApplications().application(bundleID: "invalid.gauge.no-such-app") == nil)
        #expect(WorkspaceApplications().bundleID(ofAppAt: app.url) == "com.apple.ActivityMonitor")
    }
}
