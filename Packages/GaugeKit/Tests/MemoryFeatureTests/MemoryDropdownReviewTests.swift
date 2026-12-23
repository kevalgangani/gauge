import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import SystemKit
import Testing

@testable import MemoryFeature

/// What the Memory dropdown shows beyond the board: warnings, the legend without the breakdown,
/// saved layouts, recorded history and the colour of each part.
extension MemoryDropdownTests {
    /// Shows only `sectionIDs`, with App in red, Wired in green and Compressed in blue.
    private func colored(_ monitor: MemoryMonitor, showing sectionIDs: [String]) throws {
        let customization = try #require(monitor.dropdownCustomization)
        for id in MemoryDropdown.sections.map(\.id) {
            customization.setShown(sectionIDs.contains(id), sectionID: id)
        }
        customization.setColor(RGBAColor(red: 1, green: 0, blue: 0), wellID: "app")
        customization.setColor(RGBAColor(red: 0, green: 1, blue: 0), wellID: "wired")
        customization.setColor(RGBAColor(red: 0, green: 0, blue: 1), wellID: "compressed")
    }

    private enum Pure: CaseIterable {
        case red, green, blue

        func matches(_ color: NSColor) -> Bool {
            let (red, green, blue) = (color.redComponent, color.greenComponent, color.blueComponent)
            return switch self {
            case .red: red > 0.95 && green < 0.1 && blue < 0.1
            case .green: green > 0.95 && red < 0.1 && blue < 0.1
            case .blue: blue > 0.95 && red < 0.1 && green < 0.1
            }
        }
    }

    /// The rows of pixels of `image` between `top` and `bottom` that have `color`.
    private func rows(of color: Pure, in image: NSBitmapImageRep, from top: Int, to bottom: Int) -> [Int] {
        (top..<bottom).filter { y in
            (0..<image.pixelsWide).contains { x in image.pixelColor(x: x, y: y).map(color.matches) ?? false }
        }
    }

    // MARK: Warnings

    @Test func onlyWarningAndCriticalPressureStandOut() {
        let levels: [MemoryPressure] = [.normal, .warning, .critical]
        #expect(levels.map(\.alertColor) == [nil, .yellow, .red])
    }

    /// How many pixels of the drawn view are the yellow or the red of a warning.
    private func warningPixels(_ view: some View) throws -> (yellow: Int, red: Int) {
        let image = try #require(ViewRenderer.image(of: view, width: 320, isDark: false))
        var count = (yellow: 0, red: 0)
        for x in 0..<image.pixelsWide {
            for y in 0..<image.pixelsHigh {
                guard let color = image.pixelColor(x: x, y: y), color.alphaComponent > 0.9 else { continue }
                let (red, green, blue) = (color.redComponent, color.greenComponent, color.blueComponent)
                if red > 0.85, green > 0.65, blue < 0.3 { count.yellow += 1 }
                if red > 0.85, green < 0.35, blue < 0.35 { count.red += 1 }
            }
        }
        return count
    }

    @Test(arguments: [MemoryPressure.normal, .warning, .critical])
    func thePressureIsColouredInTheOverviewAndCombinedsSummary(pressure: MemoryPressure) async throws {
        defer { store.cleanUp() }
        let monitor = await monitor(pressure: pressure)
        // Blue parts, so the only yellow or red is the warning's.
        let customization = try #require(monitor.dropdownCustomization)
        for id in MemoryDropdown.sections.map(\.id) {
            customization.setShown(id == "overview", sectionID: id)
        }
        for well in ["app", "wired", "compressed"] {
            customization.setColor(RGBAColor(red: 0, green: 0, blue: 1), wellID: well)
        }
        for (name, view) in [("overview", monitor.detailView), ("summary", monitor.combinedSummary)] {
            let pixels = try warningPixels(view)
            #expect((pixels.yellow > 0) == (pressure == .warning), "\(name): \(pixels)")
            #expect((pixels.red > 0) == (pressure == .critical), "\(name): \(pixels)")
        }
        // The pictures show the module's own colours.
        for well in ["app", "wired", "compressed"] {
            customization.setColor(nil, wellID: well)
        }
        for (name, view) in [("overview", monitor.detailView), ("summary", monitor.combinedSummary)] {
            try ViewRenderer.write(
                view.background(Color(nsColor: .windowBackgroundColor)),
                named: "Memory-\(name)-\(pressure)", width: 320)
        }
    }

    // MARK: The legend without the breakdown

    private var legendEntries: [String] {
        [("App", 0.25), ("Wired", 0.13), ("Compressed", 0.06), ("Free", 0.56)].map {
            "\($0.0), \(Formatters.percent($0.1))"
        }
    }

    /// App 25%, Wired 12.5% and Compressed 6.25% are rounded together, to the ring's 44%.
    @Test func withoutTheBreakdownTheGraphSaysEachPartsShare() async throws {
        defer { store.cleanUp() }
        let monitor = await monitor()
        monitor.dropdownCustomization?.setShown(false, sectionID: "breakdown")
        let spoken = try await spoken(monitor.detailView)
        for entry in legendEntries {
            #expect(spoken.contains(entry), "\(entry) in \(spoken)")
        }
    }

    @Test func withTheBreakdownTheGraphHasNoLegend() async throws {
        defer { store.cleanUp() }
        let spoken = try await spoken(await monitor().detailView)
        for entry in legendEntries {
            #expect(!spoken.contains(entry), "\(entry) in \(spoken)")
        }
    }

    // MARK: Saved layouts and history

    /// The keys 1.7.0 wrote. It had no "overview", which comes first; the rest is as it was left.
    @Test func aLayoutAndColourSavedBy170AreUsed() async throws {
        defer { store.cleanUp() }
        store.defaults.set(
            ["pages", "pressure", "breakdown", "processes", "apps"], forKey: "dropdown.memory.sections")
        store.defaults.set(["breakdown"], forKey: "dropdown.memory.hidden")
        store.defaults.set("#00FF00FF", forKey: "dropdown.memory.color.app")
        let customization = try #require(await monitor().dropdownCustomization)
        #expect(customization.visibleSectionIDs == ["overview", "pages", "pressure", "processes", "apps"])
        let app = NSColor(customization.color(MemoryDropdown.app)).usingColorSpace(.sRGB)
        #expect(app?.greenComponent == 1)
        #expect(app?.redComponent == 0)
    }

    @Test func aStoredRangeShowsTheRecordedMemory() async throws {
        defer { store.cleanUp() }
        let monitor = await monitor()
        let chart = try #require(monitor.historyCharts.first)
        let selection = HistoryRangeSelection()
        selection.setRange(.day, of: chart.id)
        let source = DropdownHistorySource(
            feature: MemoryMonitor.id, charts: monitor.historyCharts, selection: selection,
            load: { _, _ in
                let points = [2, 1].map { age in
                    HistoryPoint(
                        time: Int64(Date().timeIntervalSince1970) - Int64(age) * 600, min: 0.2, average: 0.4,
                        max: 0.6, count: 1)
                }
                return .points(["memory.used": points])
            },
            openWindow: {}, openSettings: {})
        let view = HostedView(monitor.detailView.environment(\.historySource, source))
        let spoken = try await view.elements { found in found.contains { $0.spoken.hasPrefix("Used, ") } }
            .map(\.spoken)
        #expect(spoken.contains("Time range, Last 24 hours"), "\(spoken)")
        #expect(spoken.contains { $0.hasPrefix("Used, ") }, "\(spoken)")
    }

    // MARK: Parts

    /// Each row of the breakdown has the dot of its own part.
    @Test func theBreakdownsDotsHaveTheirPartsColours() async throws {
        defer { store.cleanUp() }
        let monitor = await monitor()
        try colored(monitor, showing: ["breakdown"])
        let view = HostedView(monitor.detailView)
        let image = try #require(try await view.picture())
        let elements = try await view.elements()
        let height = view.window.frame.height
        let scale = CGFloat(image.pixelsHigh) / height
        for (label, expected) in [("App", Pure.red), ("Wired", .green), ("Compressed", .blue)] {
            let row = try #require(elements.first { $0.spoken.hasPrefix("\(label), ") }).frame
            let top = Int((height - row.maxY) * scale)
            let bottom = Int((height - row.minY) * scale)
            let drawn = Pure.allCases.filter { !rows(of: $0, in: image, from: top, to: bottom).isEmpty }
            #expect(drawn == [expected], "\(label)")
        }
    }

    /// Compressed lies on top of App and Wired, so it reaches higher than App alone does.
    @Test func theGraphStacksItsParts() async throws {
        defer { store.cleanUp() }
        let monitor = await monitor()
        try colored(monitor, showing: ["pressure", "breakdown"])
        let view = HostedView(monitor.detailView)
        let image = try #require(try await view.picture())
        let history = try #require(try await view.elements().first { $0.spoken.hasPrefix("Memory history") }).frame
        let height = view.window.frame.height
        let scale = CGFloat(image.pixelsHigh) / height
        let top = Int((height - history.maxY) * scale)
        let bottom = Int((height - history.minY) * scale)
        let app = try #require(rows(of: .red, in: image, from: top, to: bottom).first)
        let compressed = try #require(rows(of: .blue, in: image, from: top, to: bottom).first)
        #expect(compressed < app)
    }

    @Test func unknownSwapIsNotShownAsNone() async throws {
        defer { store.cleanUp() }
        let monitor = MemoryMonitor(
            reader: FakeMemoryReader([.success(memorySnapshot(swap: nil, at: 0))]),
            preferences: MemoryPreferences(defaults: store.defaults), settings: settings)
        await monitor.model.sample()
        let spoken = try await spoken(monitor.detailView)
        #expect(spoken.contains("Swap used, No data"), "\(spoken)")
    }
}
