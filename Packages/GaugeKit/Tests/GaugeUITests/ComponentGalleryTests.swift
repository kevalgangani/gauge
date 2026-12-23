import AppKit
import GaugeCore
import GaugeTestSupport
import SwiftUI
import Testing

@testable import GaugeUI

/// Every shared part of the dropdowns and of Settings in one picture, to look over after a change to
/// any of them: set GAUGE_RENDER_DIR to write components-light.png and components-dark.png.
@Suite @MainActor struct ComponentGalleryTests {
    @Test(arguments: [false, true])
    func everySharedPartIsDrawn(isDark: Bool) throws {
        let columns = Gallery.columns
        #expect(columns.count == 5)
        for (index, column) in columns.enumerated() {
            let image = try #require(ViewRenderer.image(of: column.view, width: column.width, isDark: isDark))
            // Each one fills its column and draws from the top to the bottom.
            let drawn = try #require(image.drawnRows())
            #expect(drawn.upperBound > 500, "column \(index)")
            #expect(image.drawnColumns(in: 0...Int(column.width) - 1) != nil, "column \(index)")
        }
    }

    @Test func writesTheGallery() async throws {
        guard ProcessInfo.processInfo.environment["GAUGE_RENDER_DIR"] != nil else { return }
        for isDark in [false, true] {
            let gallery = HostedView(
                Gallery().background(Color(nsColor: .windowBackgroundColor)), width: Gallery.width, isDark: isDark)
            // The recorded day is read as it comes on screen. Two rows show what loading looks like.
            let deadline = ContinuousClock.now + .seconds(20)
            while try await gallery.elements().filter({ $0.spoken.contains("Loading") }).count > 2,
                ContinuousClock.now < deadline
            {}
            try await WindowRenderer.write(gallery.window, named: "components", isDark: isDark)
        }
    }
}

private struct Gallery: View {
    private static let spacing: CGFloat = 28
    private static let dropdown = DropdownContainer<EmptyView, EmptyView>.width
    private static let settings: CGFloat = 560

    static var width: CGFloat { columns.map(\.width).reduce(0, +) + spacing * CGFloat(columns.count + 1) }

    static var columns: [(view: AnyView, width: CGFloat)] {
        [
            (column(named("Title bar, overview, sections") { OverviewPreviewData.dropdown }, summaries), dropdown),
            (column(named("Rings") { RingPreviewData.rings }, processes), 340),
            (column(named("Rows, one open") { rows }, bars), dropdown),
            (
                column(history(0, "History, live"), history(1, "History, a day"), history(2, "History is off")),
                dropdown
            ),
            (column(named("Settings rows") { SettingsRowsSample() }, moreSettings), settings),
        ]
    }

    var body: some View {
        HStack(alignment: .top, spacing: Self.spacing) {
            ForEach(Array(Self.columns.enumerated()), id: \.offset) { _, column in
                column.view.frame(width: column.width)
            }
        }
        .padding(Self.spacing)
    }

    // MARK: - Parts

    private static func column(_ parts: AnyView...) -> AnyView {
        AnyView(
            VStack(alignment: .leading, spacing: spacing) {
                ForEach(Array(parts.enumerated()), id: \.offset) { _, part in part }
            })
    }

    private static func named(_ name: String, @ViewBuilder _ part: () -> some View) -> AnyView {
        AnyView(
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: name).font(.caption).foregroundStyle(.secondary)
                part()
                    .background(.background, in: .rect(cornerRadius: 12))
                    .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.separator) }
            })
    }

    private static var summaries: AnyView { named("Summaries in Combined") { OverviewPreviewData.summaries } }

    private static var processes: AnyView { named("Processes, one open") { ProcessPreviewData.cpu } }

    private static var rows: some View {
        RowPreviewData.dropdown.environment(\.disclosureSelection, DisclosureSelection(openID: "cpu"))
    }

    private static var bars: AnyView {
        named("Bars beside their names, a list without a title") {
            DropdownContainer(maxHeight: 400) {
                DropdownHeader(title: "Bluetooth", context: nil, values: [])
            } content: {
                Tile(title: nil, isSetOffFromHeader: true) {
                    BarRow(inline: "Links", value: "80%", fraction: 0.8, color: GaugeColor.battery)
                    BarRow(inline: "Ladeschale", value: "14%", fraction: 0.14, color: .red)
                }
            }
        }
    }

    private static func history(_ index: Int, _ name: String) -> AnyView {
        named(name) { HistorySectionPreviewData.pictures[index].view }
    }

    private static var moreSettings: AnyView {
        named("Slider with a second line, colours") {
            Form {
                SliderRow(
                    title: Text(verbatim: "Delay"),
                    detail: Text(verbatim: "Letting go sooner switches without showing anything."),
                    value: .constant(0.4), in: 0...1, step: 0.1, text: "0.4 s")
                LabeledContent {
                    ColorWell("User", color: .constant(nil), standard: GaugeColor.userLoad)
                    ColorWell(
                        "System", color: .constant(RGBAColor(red: 0.6, green: 0.2, blue: 0.8)),
                        standard: GaugeColor.systemLoad)
                } label: {
                    Text(verbatim: "Colours")
                }
            }
            .formStyle(.grouped)
            .fixedSize(horizontal: false, vertical: true)
        }
    }
}
