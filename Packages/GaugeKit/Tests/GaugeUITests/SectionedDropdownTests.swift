import AppKit
import GaugeCore
import GaugeTestSupport
import SwiftUI
import Testing

@testable import GaugeUI

@Suite(.survivesRunLoopStops) @MainActor struct SectionedDropdownTests {
    private typealias Dropdown = SectionedDropdown<EmptyView, EmptyView>

    @Test func onlySectionsWithSomethingToShowAreShownInTheUsersOrder() {
        #expect(
            Dropdown.visible(
                order: ["overview", "gpu", "apps"], present: ["overview"], hasApps: false, isSummary: false)
                == ["overview"])
        #expect(
            Dropdown.visible(
                order: ["graph", "apps", "overview"], present: ["overview", "graph"], hasApps: true, isSummary: false)
                == ["graph", "apps", "overview"])
        // The apps row is there when it has apps, whatever the module says.
        #expect(
            Dropdown.visible(order: ["apps", "graph"], present: ["apps", "graph"], hasApps: false, isSummary: false)
                == ["graph"])
    }

    /// Whatever its place in the module's own dropdown, and even when it is hidden there: the Combined
    /// dropdown always draws the ring and the readings beside it.
    @Test(arguments: [["graph", "overview"], ["graph"], []])
    func aSummaryIsTheOverviewWhereverItIs(order: [String]) {
        #expect(
            Dropdown.visible(order: order, present: ["overview", "graph"], hasApps: true, isSummary: true)
                == ["overview"])
        #expect(
            Dropdown.visible(order: order, present: ["overview", "graph"], hasApps: false, isSummary: false) == order)
    }

    /// A module without an overview, or whose overview has nothing to show.
    @Test func withoutAnOverviewASummaryIsTheFirstShownSection() {
        #expect(
            Dropdown.visible(
                order: ["overview", "graph"], present: ["overview", "graph"], hasApps: true, isSummary: true)
                == ["overview"])
        #expect(
            Dropdown.visible(order: ["gpu", "graph"], present: ["graph"], hasApps: true, isSummary: true) == ["graph"])
    }

    private static let sections = [
        DropdownSection.overview, DropdownSection(id: "graph", title: "Graph"),
        DropdownSection(id: "details", title: "Details", isShownByDefault: false), .apps,
    ]

    private func dropdown(_ customization: DropdownCustomization?) -> some View {
        SectionedDropdown(
            customization: customization, sections: Self.sections, present: ["overview", "graph", "details"]
        ) {
            DropdownHeader(title: "CPU", context: nil, value: "24", unit: "%")
        } section: { id in
            Tile(title: nil) { Text(verbatim: "Section \(id)") }
        }
    }

    @Test func withoutACustomizationTheDefaultSectionsShow() async throws {
        let spoken = try await HostedView(dropdown(nil)).elements().map(\.spoken)
        #expect(spoken == ["CPU", "Section overview", "Section graph"])
    }

    @Test func theUsersOrderAndColoursApply() async throws {
        let store = TestDefaults()
        defer { store.cleanUp() }
        let customization = DropdownCustomization(
            featureID: "cpu", sections: Self.sections, colorWells: [.sectionTitles],
            settings: SettingsStore(defaults: store.defaults))
        customization.setOrder(["graph", "overview", "details", "apps"])
        customization.setShown(false, sectionID: "details")
        let spoken = try await HostedView(dropdown(customization)).elements().map(\.spoken)
        #expect(spoken == ["CPU", "Section graph", "Section overview"])
    }

    // MARK: Hairlines

    private func hairlines(@ViewBuilder _ sections: () -> some View) throws -> [Int] {
        let view = DropdownContainer(maxHeight: 900) {
            Color.clear.frame(height: 20)
        } content: {
            sections()
        }
        return try #require(ViewRenderer.image(of: view, width: 320, isDark: false)).hairlineRows
    }

    private var overview: some View {
        OverviewSection(rows: []) { Color.clear.frame(height: 40) }
    }

    private var untitled: some View { Tile(title: nil) { Color.clear.frame(height: 20) } }

    @Test func oneHairlineSeparatesTwoSections() throws {
        #expect(
            try hairlines {
                overview
                untitled
            }.count == 1)
        #expect(
            try hairlines {
                untitled
                overview
            }.count == 1)
        #expect(
            try hairlines {
                untitled
                untitled
                untitled
            }.count == 2)
    }

    /// Content without a title carries on from the title bar; a section title is set off from it.
    @Test func theFirstSectionHasAHairlineOnlyUnderATitle() throws {
        #expect(try hairlines { overview }.isEmpty)
        #expect(try hairlines { untitled }.isEmpty)
        #expect(try hairlines { Tile(title: "Usage history") { Color.clear.frame(height: 20) } }.count == 1)
    }

    /// A list without a title, such as the Bluetooth devices, can ask to be set off too.
    @Test func anUntitledSectionCanAskForTheHairlineUnderTheHeader() throws {
        let list = Tile(title: nil, isSetOffFromHeader: true) { Color.clear.frame(height: 20) }
        #expect(try hairlines { list }.count == 1)
        // Between two sections there is one anyway.
        #expect(
            try hairlines {
                overview
                list
            }.count == 1)
        #expect(try hairlines { list.environment(\.isDropdownSummary, true) }.isEmpty)
    }

    // MARK: Opening rows

    private static let rowIDs = (0..<12).map { "row\($0)" }

    private func long(_ selection: DisclosureSelection) -> some View {
        SectionedDropdown(
            customization: nil, sections: Self.rowIDs.map { DropdownSection(id: $0, title: "Row") },
            present: Set(Self.rowIDs)
        ) {
            DropdownHeader(title: "CPU", context: nil, value: nil, unit: nil)
        } section: { id in
            Tile(title: nil) {
                DisclosureRow(id: id) {
                    Text(verbatim: id)
                } trailing: {
                    Text(verbatim: "5%")
                } detail: {
                    Text(verbatim: "Detail of \(id)").frame(height: 300)
                }
            }
        }
        .environment(\.disclosureSelection, selection)
        .environment(\.dropdownVisibleHeight, 700)
    }

    /// The Combined dropdown opens a module as a whole, not a row inside its summary.
    @Test func rowsCannotOpenInASummary() async throws {
        let view = long(DisclosureSelection(openID: "row0")).environment(\.isDropdownSummary, true)
        let elements = try await HostedView(view).elements()
        #expect(elements.map(\.spoken) == ["row0, 5%"])
        #expect(elements.allSatisfy { !$0.isButton })
    }

    @Test func aLongDropdownStaysOnScreen() {
        for openID in [nil, "row0", "row11"] {
            let view = long(DisclosureSelection(openID: openID))
            #expect(NSHostingView(rootView: view).fittingSize.height <= 700)
        }
    }

    /// Opening the last row makes the dropdown scroll; the row it opens is scrolled into view.
    @Test func theLastRowCanBeOpenedAndIsScrolledIntoView() async throws {
        let selection = DisclosureSelection()
        let tree = HostedView(long(selection))
        #expect(tree.scrollView == nil)
        try #require(try await tree.element("row11")).press()
        #expect(selection.openID == "row11")
        try await tree.resizeToFit()
        let scrollView = try #require(tree.scrollView)
        #expect(tree.window.frame.height <= 700)
        let document = try #require(scrollView.documentView)
        // It scrolls there with an animation.
        #expect(await waitUntil { scrollView.documentVisibleRect.maxY >= document.frame.height - 12 })
        #expect(try await tree.elements().contains { $0.spoken == "Detail of row11" })
    }

    /// Set GAUGE_RENDER_DIR to write rows-open-{light,dark}.png.
    @Test func rendersAnOpenRow() throws {
        let view = RowPreviewData.dropdown.environment(\.disclosureSelection, DisclosureSelection(openID: "cpu"))
        try ViewRenderer.write(view, named: "rows-open", width: 320)
    }
}

@Suite(.survivesRunLoopStops) @MainActor struct RelatedModuleRowTests {
    @Test func aModuleThatIsOffShowsNothing() {
        let row = RelatedModuleRow("gpu")
        #expect(NSHostingView(rootView: row).fittingSize.height == 0)
    }

    @Test func theRowIsAButtonThatOpensTheModule() async throws {
        final class Box { var opened: [FeatureID] = [] }
        let box = Box()
        let action = RelatedModulesAction(
            summary: { $0 == "gpu" ? RelatedSummary(title: "GPU", symbolName: "gauge.gpu", value: "17%") : nil },
            open: { box.opened.append($0) })
        let tree = HostedView(RelatedModuleRow("gpu").environment(\.relatedModules, action))
        let button = try #require(try await tree.elements().first)
        #expect(button.isButton)
        #expect(button.spoken == "GPU, 17%")
        button.press()
        #expect(box.opened == ["gpu"])
    }
}

@Suite(.survivesRunLoopStops) @MainActor struct OverviewTitleTests {
    private func view(isSummary: Bool) -> some View {
        OverviewSection(rows: [OverviewRow(id: "load", symbolName: "cpu", value: "2.07", label: "Load average")]) {
            RingView(parts: [], valueText: "24%", label: "CPU load")
        }
        .environment(\.isDropdownSummary, isSummary)
    }

    @Test func aSummaryShowsTheTitleItIsGiven() async throws {
        final class Box { var presses = 0 }
        let box = Box()
        let title = AnyView(Button("CPU") { box.presses += 1 })
        let tree = HostedView(view(isSummary: true).environment(\.overviewTitle, title))
        let elements = try await tree.elements()
        #expect(elements.map(\.spoken) == ["CPU load, 24%", "CPU", "Load average, 2.07"])
        elements[1].press()
        #expect(box.presses == 1)
    }

    @Test func aDropdownsOwnOverviewDoesNot() async throws {
        let tree = HostedView(view(isSummary: false).environment(\.overviewTitle, AnyView(Text("CPU"))))
        #expect(try await tree.elements().map(\.spoken) == ["CPU load, 24%", "Load average, 2.07"])
    }
}
