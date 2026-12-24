import GaugeCore
import SwiftUI
import SystemKit

/// A Combined dropdown with made-up modules, for Xcode previews and the render tests.
@MainActor
enum CombinedPreviewData {
    /// The modules most people have in it, all well.
    static let modules = [cpu, gpu, memory(isWarning: false), disk, sensors, network, battery]

    /// What the modules show when something is wrong or missing, and one without an overview.
    static let states = [
        memory(isWarning: true),
        module(
            DiskPreviewName.self, OverviewPreviewReading(value: "", rows: [("Free", ""), ("Read", "")]), fraction: 0),
        module(
            GPUPreviewName.self, OverviewPreviewReading(value: nil, rows: [("Renderer", nil), ("Tiler", nil)]),
            fraction: 0),
        keepAwake,
    ]

    /// The dropdown with the block of `open` open. As high as `maxHeight` at most, past that it scrolls.
    static func dropdown(
        _ modules: [any Feature], open: (any Feature)? = nil, maxHeight: CGFloat = 1_200, isPaused: Bool = false
    ) -> some View {
        DropdownContainer(maxHeight: maxHeight) {
            DropdownHeader(title: "Combined", context: nil, value: nil, unit: nil)
        } content: {
            ForEach(modules, id: \.featureID) { CombinedBlock($0) {} }
        }
        .environment(
            \.disclosureSelection, DisclosureSelection(openID: open.map { CombinedBlock.id(of: $0.featureID) })
        )
        .environment(\.isMonitoringPaused, isPaused)
        .environment(\.openModuleSettings) {}
    }

    // MARK: Modules

    static let cpu = module(
        CPUPreviewName.self,
        OverviewPreviewReading(value: "24%", rows: [("Load average", "2.07"), ("Uptime", "4 days, 18 hr")]),
        parts: RingPreviewData.cores, detail: { AnyView(cpuDetail) })

    private static let gpu = module(
        GPUPreviewName.self, OverviewPreviewReading(value: "17%", rows: [("Renderer", "16%"), ("Tiler", "9%")]),
        parts: [RingPart(fraction: 1, color: GaugeColor.gpu, fill: 0.17)])

    private static func memory(isWarning: Bool) -> any Feature {
        module(
            MemoryPreviewName.self,
            OverviewPreviewReading(
                value: isWarning ? "94%" : "79%",
                rows: [
                    ("Used of 36 GB", isWarning ? "33.84 GB" : "28.44 GB"),
                    ("Pressure", isWarning ? "Warning" : "Normal"),
                ],
                warnings: isWarning ? ["Pressure": .yellow] : [:]),
            parts: RingPreviewData.memory)
    }

    private static let disk = module(
        DiskPreviewName.self, OverviewPreviewReading(value: "62%", rows: [("Free", "382.3 GB"), ("Read", "1.8 MB/s")]),
        fraction: 0.62, color: .blue)
    private static let sensors = module(
        SensorsPreviewName.self,
        OverviewPreviewReading(value: "62°", rows: [("Hottest", "CPU die"), ("Fastest fan", "1,994 rpm")]),
        fraction: 0.62, color: .orange)
    private static let network = module(
        NetworkPreviewName.self,
        OverviewPreviewReading(value: nil, rows: [("Download", "8.4 MB/s"), ("Upload", "1.2 MB/s")]),
        symbol: "arrow.up.arrow.down")
    private static let battery = module(
        BatteryPreviewName.self,
        OverviewPreviewReading(value: "80%", rows: [("Charging", "Full in 38 min"), ("Maximum capacity", "91%")]),
        fraction: 0.8, color: .green)
    private static let keepAwake: any Feature = PreviewModule<KeepAwakePreviewName>(
        sections: [],
        summary: AnyView(
            VStack(spacing: 6) {
                RingView(
                    parts: [RingPart(fraction: 0.7, color: .orange)], valueText: "4:40", unitText: "left",
                    label: "Time left")
                ValueRow(label: "Keep the display on too", value: "On")
            }), detail: { nil })

    private static func module<Name: PreviewModuleName>(
        _ name: Name.Type, _ reading: OverviewPreviewReading, fraction: Double = 1, color: Color = .blue,
        parts: [RingPart]? = nil, symbol: String? = nil, detail: @escaping () -> AnyView? = { AnyView(EmptyView()) }
    ) -> any Feature {
        let rows = reading.rows.map { label, value in
            OverviewRow(
                id: label, symbolName: "circle", value: value, label: .init(stringLiteral: label),
                warning: reading.warnings[label])
        }
        let overview = OverviewSection(rows: rows) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.system(size: 20, weight: .medium))
                    .foregroundStyle(.blue)
                    .frame(width: 50, height: 50)
                    .background(.blue.opacity(0.2), in: .circle)
            } else {
                RingView(
                    parts: parts ?? [RingPart(fraction: fraction, color: color)], valueText: reading.value,
                    label: .init(stringLiteral: Name.name), isAvailable: reading.value != nil)
            }
        }
        return PreviewModule<Name>(sections: [.overview], summary: AnyView(overview), detail: detail)
    }

    private static var cpuDetail: some View {
        let names: [(String, Double)] = [("Xcode", 1.42), ("Safari", 0.386), ("Photos", 0.213)]
        return VStack(spacing: 10) {
            HistoryChart(
                series: [
                    ChartSeries(id: "user", color: GaugeColor.userLoad, label: "User", values: wave(0.12, 0.45)),
                    ChartSeries(id: "system", color: GaugeColor.systemLoad, label: "System", values: wave(0.04, 0.1)),
                ],
                range: 0...1, stacked: true, label: "CPU history")
            VStack(spacing: 4) {
                ForEach(names, id: \.0) { name, share in
                    ValueRow(label: name, value: share.formatted(.percent.precision(.fractionLength(1))))
                }
            }
        }
    }

    private static func wave(_ floor: Double, _ height: Double) -> [Double] {
        (0..<60).map { floor + height * max(0, sin(Double($0) / 6 - 1)) * (0.7 + 0.3 * cos(Double($0))) }
    }
}

/// What the overview of a made-up module shows.
struct OverviewPreviewReading {
    let value: String?
    let rows: [(String, String?)]
    var warnings: [String: Color] = [:]
}

/// The name of a made-up module. A module's name belongs to its type, so each has a type of its own.
protocol PreviewModuleName {
    static var name: String { get }
}

enum CPUPreviewName: PreviewModuleName { static let name = "CPU" }
enum GPUPreviewName: PreviewModuleName { static let name = "GPU" }
enum MemoryPreviewName: PreviewModuleName { static let name = "Memory" }
enum DiskPreviewName: PreviewModuleName { static let name = "Disk" }
enum SensorsPreviewName: PreviewModuleName { static let name = "Sensors" }
enum NetworkPreviewName: PreviewModuleName { static let name = "Network" }
enum BatteryPreviewName: PreviewModuleName { static let name = "Battery" }
enum KeepAwakePreviewName: PreviewModuleName { static let name = "Keep Awake" }

/// A made-up module, for pictures.
@MainActor
final class PreviewModule<Name: PreviewModuleName>: Feature {
    static var id: FeatureID { FeatureID(rawValue: Name.name) }
    static var displayName: LocalizedStringResource { LocalizedStringResource(stringLiteral: Name.name) }
    static var symbolName: String { "circle" }

    private let summary: AnyView
    private let detail: () -> AnyView?
    let dropdownCustomization: DropdownCustomization?

    init(sections: [DropdownSection], summary: AnyView, detail: @escaping () -> AnyView?) {
        self.summary = summary
        self.detail = detail
        dropdownCustomization = DropdownCustomization(
            featureID: Self.id, sections: sections, colorWells: [], present: { [] })
    }

    let isAvailable = true
    var menuBarItems: [MenuBarItem] { [] }
    var settingsView: AnyView? { nil }
    var detailView: AnyView { summary }
    var combinedDetail: AnyView? { detail() }
    func start(sampler: Sampler) {}
    func stop() {}
    func detailDidOpen() {}
    func detailDidClose() {}
}

#Preview("Combined, light") {
    CombinedPreviewData.dropdown(CombinedPreviewData.modules, open: CombinedPreviewData.cpu).preferredColorScheme(
        .light)
}

#Preview("Combined, states, dark") {
    CombinedPreviewData.dropdown(CombinedPreviewData.states).preferredColorScheme(.dark)
}
