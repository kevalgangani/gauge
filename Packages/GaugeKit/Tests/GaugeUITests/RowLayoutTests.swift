import AppKit
import GaugeCore
import GaugeTestSupport
import SwiftUI
import Testing

@testable import GaugeUI

/// The rows of a dropdown share one right edge, and a long name gives way to the value.
@Suite @MainActor struct RowLayoutTests {
    private static let longName = String(repeating: "Long name ", count: 4)
    private static let value = "1,400%"

    enum Kind: CaseIterable { case value, dotted, bar, inlineBar, disclosure, closed, related }

    @ViewBuilder private func row(_ kind: Kind, name: String) -> some View {
        switch kind {
        case .value: ValueRow(label: name, value: Self.value)
        case .dotted: ValueRow(label: name, value: Self.value, dot: .clear)
        case .bar: BarRow(name: name, value: Self.value, fraction: nil, color: .clear) { Text(verbatim: "") }
        case .inlineBar: BarRow(inline: name, value: Self.value, fraction: nil, color: .clear)
        case .disclosure, .closed:
            DisclosureRow(id: "row", canOpen: kind == .disclosure) {
                Text(verbatim: name)
            } trailing: {
                Text(verbatim: Self.value)
            } detail: {
                EmptyView()
            }
        case .related:
            RelatedModuleRow("gpu")
        }
    }

    /// The picture's last 50 columns, where the value is.
    private func valuePixels(_ kind: Kind, name: String) throws -> [NSColor?] {
        let summary = RelatedSummary(
            title: .verbatim(name), symbolName: "cpu", value: Self.value)
        let view = row(kind, name: name)
            .font(.callout)
            .environment(\.disclosureSelection, DisclosureSelection())
            .environment(\.relatedModules, RelatedModulesAction(summary: { _ in summary }, open: { _ in }))
        let image = try #require(ViewRenderer.image(of: view, width: 292, isDark: false))
        return (0..<image.pixelsHigh).flatMap { y in
            (image.pixelsWide - 50..<image.pixelsWide).map { image.colorAt(x: $0, y: y) }
        }
    }

    @Test(arguments: Kind.allCases)
    func aLongNameNeverCutsTheValue(_ kind: Kind) throws {
        let short = try valuePixels(kind, name: "A")
        #expect(short.contains { ($0?.alphaComponent ?? 0) > 0.5 })
        #expect(try valuePixels(kind, name: Self.longName) == short)
    }

    @Test func everyRowEndsAtTheSameEdge() throws {
        let edges = try Kind.allCases.filter { $0 != .related }.map { kind in
            let view = row(kind, name: Self.longName).font(.callout)
                .environment(\.disclosureSelection, DisclosureSelection())
            let image = try #require(ViewRenderer.image(of: view, width: 292, isDark: false))
            return try #require(image.drawnColumns(in: 100...291, rows: 0..<14)).upperBound
        }
        #expect(Set(edges).count == 1, "\(edges)")
    }

    @Test func aLongValueWrapsWhenAsked() {
        let address = "2405:201:201c:5258:6:40ad:b56e:9ade:ffff:ffff"
        func height(wraps: Bool) -> CGFloat {
            NSHostingView(rootView: ValueRow(label: "IPv6 address", value: address, wraps: wraps).frame(width: 292))
                .fittingSize.height
        }
        #expect(height(wraps: true) > height(wraps: false) * 1.5)
    }

    @Test func aLoadingRowIsAsTallAsALoadedOne() {
        func height(_ row: ValueRow) -> CGFloat { NSHostingView(rootView: row.frame(width: 292)).fittingSize.height }
        #expect(
            height(ValueRow(label: "Public IP", value: nil, isLoading: true))
                == height(ValueRow(label: "Public IP", value: "203.0.113.7")))
    }

    @Test func aBarRowGrowsOnlyWithItsCaptions() {
        func height(_ row: BarRow<EmptyView>) -> CGFloat {
            NSHostingView(rootView: row.frame(width: 292)).fittingSize.height
        }
        let plain = BarRow(name: "Backup", value: "140 GB free", fraction: 0.93, color: .red)
        let captioned = BarRow(
            name: "Backup", value: "140 GB free", fraction: 0.93, color: .red, leading: "External",
            trailing: "1.86 of 2 TB used")
        #expect(height(captioned) > height(plain))
        #expect(height(BarRow(inline: "Fan 1", value: "1,860 rpm", fraction: 0.1, color: .blue)) < height(plain))
    }

    // MARK: What VoiceOver reads

    @Test func rowsReadAsOneElement() async throws {
        let view = VStack {
            ValueRow(label: "Used", value: "8 GB", dot: .blue)
            ValueRow(label: "Swap", value: nil)
            ValueRow(label: "Router", value: LoadState.loading.text(nil))
            BarRow(name: "Backup", value: "140 GB free", fraction: 0.93, color: .red, leading: "External") {
                Button("Eject") {}
            }
            BarRow(inline: "Fan 1", value: "1,860 rpm", fraction: 0.1, color: .blue)
            PairRow(("Downloaded", "18.2 GB"), ("Uploaded", nil))
            WarningLabel(Text(verbatim: "Couldn't mute."))
        }
        let elements = try await AccessibilityTree(view).elements()
        #expect(
            elements.map(\.spoken) == [
                "Used, 8 GB", "Swap, No data", "Router, Loading", "Backup, 140 GB free, External", "Eject",
                "Fan 1, 1,860 rpm", "Downloaded, 18.2 GB", "Uploaded, No data", "Couldn't mute.",
            ])
    }

    @Test func aSectionShowsItsContentOnlyWhenReady() async throws {
        func spoken(_ state: LoadState) async throws -> [String] {
            try await AccessibilityTree(LoadStateView(state) { Text(verbatim: "Rows") }).elements().map(\.spoken)
        }
        #expect(try await spoken(.ready) == ["Rows"])
        #expect(try await spoken(.unavailable) == ["No data"])
        #expect(try await spoken(.loading).contains { $0.contains("Loading") })
    }

    @Test func loadStatesHaveATextForAMissingValue() {
        #expect(LoadState.loading.text(nil).isEmpty)
        #expect(LoadState.unavailable.text(nil) == "—")
        #expect(LoadState.ready.text(nil) == "—")
        #expect(LoadState.ready.text("5%") == "5%")
        // A value that is there wins over the state.
        #expect(LoadState.loading.text("5%") == "5%")
    }

    @Test func missingValuesAreSpokenInWords() {
        #expect(ValueRow.spokenText(nil) == "No data")
        #expect(ValueRow.spokenText("—") == "No data")
        #expect(ValueRow.spokenText("") == "Loading")
        #expect(ValueRow.spokenText("5%") == "5%")
    }

    @Test func theLoadingBoxKeepsRoomForItsRows() {
        let view = LoadStateView(.loading, minHeight: 80) { EmptyView() }
        #expect(NSHostingView(rootView: view).fittingSize.height == 80)
    }

    /// Set GAUGE_RENDER_DIR to write rows-{light,dark}.png.
    @Test func rendersTheRows() throws {
        try ViewRenderer.write(RowPreviewData.dropdown, named: "rows", width: 320)
    }
}
