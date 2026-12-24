import AppKit
import GaugeCore
import GaugeTestSupport
import SwiftUI
import Testing

@testable import GaugeUI

/// Pins one module's block of the Combined dropdown.
@Suite(.survivesRunLoopStops) @MainActor struct CombinedBlockTests {
    private final class Log { var opened = 0 }

    private let store = TestDefaults()
    private let selection = DisclosureSelection()
    private let log = Log()

    private func feature(marks: Bool = true, hasOverview: Bool = true) -> BlockFeature {
        let sections = [
            DropdownSection(id: "graph", title: "Usage history", isInCombined: marks),
            DropdownSection(id: "processes", title: "Top processes", isInCombined: marks),
        ]
        return BlockFeature(
            DropdownCustomization(
                featureID: BlockFeature.id, sections: hasOverview ? [.overview] + sections : sections, colorWells: [],
                settings: SettingsStore(defaults: store.defaults)))
    }

    private func block(_ feature: BlockFeature) -> some View {
        DropdownContainer(maxHeight: 700) {
            EmptyView()
        } content: {
            CombinedBlock(feature) { [log] in log.opened += 1 }
        }
        .environment(\.disclosureSelection, selection)
    }

    private func lines(_ tree: HostedView) async throws -> [String] {
        try await tree.elements().map(\.spoken)
    }

    /// The button with the module's name.
    private func name(_ tree: HostedView) async throws -> AccessibilityElement {
        try #require(try await tree.elements().first { $0.label == "CPU" })
    }

    @Test func theNameOpensTheBlockAndTheButtonTheModule() async throws {
        let tree = HostedView(block(feature()))
        #expect(try await lines(tree) == ["CPU load, 24%", "CPU, Collapsed", "Load average, 2.07"])
        try await name(tree).press(until: { selection.openID != nil })
        #expect(selection.openID == CombinedBlock.id(of: "cpu"))
        try await tree.resizeToFit()
        #expect(
            try await lines(tree) == [
                "CPU load, 24%", "CPU, Expanded", "Load average, 2.07", "CPU history, User: 24%", "Xcode, 142%",
                "Safari, 39%", "Photos, 21%", "Open CPU",
            ])
        #expect(log.opened == 0)
        try #require(try await tree.element("Open CPU")).press(until: { log.opened > 0 })
        #expect(log.opened == 1)
        try await name(tree).press(until: { selection.openID == nil })
        #expect(selection.openID == nil)
    }

    /// Opening a block that only holds a button would be a click for nothing.
    @Test func withNothingToAddTheNameLeadsToTheModule() async throws {
        let tree = HostedView(block(feature(marks: false)))
        #expect(try await lines(tree) == ["CPU load, 24%", "CPU", "Load average, 2.07"])
        try await name(tree).press(until: { log.opened > 0 })
        #expect(log.opened == 1 && selection.openID == nil)
    }

    /// Keep Awake and Bluetooth, whose overview has no place for it.
    @Test func aModuleWithoutAnOverviewHasItsNameAbove() async throws {
        let spoken = try await lines(HostedView(block(feature(hasOverview: false))))
        #expect(spoken.first == "CPU, Collapsed")
        #expect(spoken.filter { $0.hasPrefix("CPU, ") }.count == 1)
    }

    /// Without the Combined dropdown around it nothing can open.
    @Test func withoutASelectionTheNameLeadsToTheModule() async throws {
        let tree = HostedView(CombinedBlock(feature()) { [log] in log.opened += 1 })
        let name = try await name(tree)
        #expect(name.spoken == "CPU")
        name.press(until: { log.opened > 0 })
        #expect(log.opened == 1)
    }

    /// A click beside the name opens the block too.
    @Test func aClickAnywhereOnTheOverviewOpensIt() async throws {
        let window = ActiveApp.Window(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 90), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        window.contentView = NSHostingView(rootView: block(feature()))
        try await ActiveApp.pretending {
            try await ActiveApp.bringToFront(window)
            // The first click after a window comes to the front can go to that alone.
            for _ in 0..<5 where selection.openID == nil {
                try await ActiveApp.click(CGPoint(x: 40, y: 45), in: window)
                _ = await waitUntil(timeout: .seconds(2)) { selection.openID != nil }
            }
            #expect(selection.openID == CombinedBlock.id(of: "cpu"))
        }
    }

    /// The background says what belongs to the open block; closed ones have none.
    @Test func anOpenBlockStandsOutFromEdgeToEdge() async throws {
        func brightness(x: Double) async throws -> Double {
            let tree = HostedView(block(feature()).background(.white))
            try await tree.resizeToFit()
            let image = try #require(try await tree.picture())
            return Double(image.color(x: x, y: Double(image.size.height) - 5)?.brightnessComponent ?? 0)
        }
        #expect(try await brightness(x: 2) == 1)
        selection.toggle(CombinedBlock.id(of: "cpu"))
        let (left, right) = (try await brightness(x: 2), try await brightness(x: 318))
        #expect(left < 0.98 && left == right)
    }

    // MARK: Pictures

    /// Past the height of the screen the blocks scroll under the title bar.
    @Test func manyBlocksScroll() async throws {
        let all = HostedView(CombinedPreviewData.dropdown(CombinedPreviewData.modules, maxHeight: 1_200))
        _ = try await all.elements()
        #expect(all.scrollView == nil)
        let capped = HostedView(CombinedPreviewData.dropdown(CombinedPreviewData.modules, maxHeight: 400))
        _ = try await capped.elements()
        #expect(capped.scrollView != nil)
        #expect(capped.window.frame.height == 400)
    }

    /// Set GAUGE_RENDER_DIR to write combined{,-open,-states,-paused,-scrolling}-{light,dark}.png.
    @Test func rendersTheCombinedDropdown() throws {
        typealias Data = CombinedPreviewData
        let background = Color(nsColor: .windowBackgroundColor)
        let pictures: [(String, AnyView)] = [
            ("combined", AnyView(Data.dropdown(Data.modules))),
            ("combined-open", AnyView(Data.dropdown(Data.modules, open: Data.cpu))),
            ("combined-states", AnyView(Data.dropdown(Data.states))),
            ("combined-paused", AnyView(Data.dropdown(Data.modules, isPaused: true))),
            ("combined-scrolling", AnyView(Data.dropdown(Data.modules, maxHeight: 400))),
        ]
        for (name, view) in pictures {
            try ViewRenderer.write(view.background(background), named: name, width: 320)
        }
        #expect(try #require(ViewRenderer.image(of: pictures[0].1, width: 320, isDark: false)).size.height > 500)
    }
}
