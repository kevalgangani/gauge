import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import GaugeFeatures

/// Pins what the Combined dropdown shows of the app's own modules, and draws the pictures of it.
///
/// Never of sample modules: those followed the board, and once hid that Battery's block didn't.
@Suite(.serialized) @MainActor struct CombinedDropdownTests {
    /// The dropdown stacking `modules`, with the block of `open` open.
    private func dropdown(
        _ modules: MadeUpModules, open: FeatureID? = nil, maxHeight: CGFloat = 2_000, isPaused: Bool = false
    ) -> some View {
        DropdownContainer(maxHeight: maxHeight) {
            DropdownHeader(title: "Combined")
        } content: {
            ForEach(modules.all, id: \.featureID) { CombinedBlock($0) {} }
        }
        .environment(\.disclosureSelection, DisclosureSelection(openID: open.map(CombinedBlock.id(of:))))
        .environment(\.isMonitoringPaused, isPaused)
        .environment(\.openModuleSettings) {}
    }

    /// What VoiceOver reads of a module's block.
    private func spoken(_ feature: any Feature) async throws -> [String] {
        let view = CombinedBlock(feature) {}.environment(\.disclosureSelection, DisclosureSelection())
        // The space that keeps a number with its unit reads as any other.
        return try await HostedView(view.frame(width: 292)).elements().map {
            $0.spoken.replacingOccurrences(of: "\u{00A0}", with: " ")
        }
    }

    @Test func eachBlockShowsItsReadings() async throws {
        let modules = await MadeUpModules(.fine)
        let blocks: [(FeatureID, [String])] = [
            ("cpu", ["CPU load, 24%", "CPU, Collapsed", "1 min load, 2.07", "Uptime, 4 days, 18 hr"]),
            ("gpu", ["GPU load, 17%", "GPU, Collapsed", "Renderer, 16%", "Tiler, 9%"]),
            ("memory", ["Memory used, 79%", "Memory, Collapsed", "Used of 36 GB, 28.44 GB", "Pressure, Normal"]),
            (
                "sensors",
                [
                    "Hottest temperature, 62°C", "Sensors, Collapsed", "Hottest sensor, CPU die",
                    "Fastest fan, 1,994 rpm",
                ]
            ),
            ("network", ["Network, Collapsed", "Download, 8.4 MB/s", "Upload, 1.2 MB/s"]),
            ("disk", ["Disk used, 62%", "Disk, Collapsed", "Free, 382 GB", "Read / write, 1.8 MB/s / 344 kB/s"]),
            ("battery", ["Battery, 80%", "Battery, Collapsed", "Charging, Full in 38 min", "Maximum capacity, 91%"]),
        ]
        for (id, lines) in blocks {
            let said = try await spoken(modules[id])
            #expect(said == lines, "\(said)")
        }
        #expect(try await spoken(modules["bluetooth"]).first == "Bluetooth, 2 devices")
        // Without an overview: the volume and the outputs, and the volume only there.
        let sound = try await spoken(modules["sound"])
        #expect(sound.first == "Sound" && sound.filter { $0.contains("45%") }.count <= 1, "\(sound)")
        #expect(sound.last == "Studio Display, Thunderbolt" && !sound.contains("App volume"), "\(sound)")
        #expect(try await spoken(modules["keepAwake"]).first == "Keep Awake")
    }

    /// Beside a ring, a clock face or Network's symbol: the column before them is as wide for each.
    @Test func theNamesStandUnderEachOther() async throws {
        let modules = await MadeUpModules(.fine)
        let named = modules.all.filter(\.hasNameInSummary)
        let names = Set(named.map { String(localized: type(of: $0).displayName) })
        // Kept: the places are those in its window.
        let view = HostedView(dropdown(modules))
        let elements = try await view.elements().filter {
            names.contains($0.label) && $0.spoken.hasSuffix("Collapsed")
        }
        #expect(elements.count == named.count && named.count > 5)
        let places = elements.map { ($0.frame.minX - view.window.frame.minX).rounded() }
        #expect(Set(places).count == 1 && places.allSatisfy { $0 > 50 }, "\(places)")
    }

    /// Past the height of the screen the blocks scroll under the title bar.
    @Test func manyBlocksScroll() async throws {
        let modules = await MadeUpModules(.fine)
        let all = HostedView(dropdown(modules))
        _ = try await all.elements()
        #expect(all.scrollView == nil)
        let capped = HostedView(dropdown(modules, maxHeight: 400))
        _ = try await capped.elements()
        #expect(capped.scrollView != nil)
        #expect(capped.window.frame.height == 400)
    }

    // MARK: Pictures

    /// Set GAUGE_RENDER_DIR to write combined-{light,dark}.png, one with each module's block open, and those of
    /// the other Macs, paused and scrolling.
    @Test(.enabled(if: ViewRenderer.writes)) func pictures() async throws {
        func write(_ view: some View, _ name: String) throws {
            try ViewRenderer.write(view.background(Color(nsColor: .windowBackgroundColor)), named: name, width: 320)
        }
        for mac in MadeUpModules.Mac.allCases {
            let modules = await MadeUpModules(mac, samples: 300)
            try write(dropdown(modules), mac == .fine ? "combined" : "combined-\(mac)")
            guard mac == .fine else { continue }
            try write(dropdown(modules, isPaused: true), "combined-paused")
            try write(dropdown(modules, maxHeight: 400), "combined-scrolling")
            try write(
                dropdown(modules, open: "memory").environment(\.layoutDirection, .rightToLeft), "combined-right-to-left"
            )
            for feature in modules.all where feature.combinedDetail != nil {
                try write(dropdown(modules, open: feature.featureID), "combined-\(feature.featureID.rawValue)")
            }
        }
    }
}
