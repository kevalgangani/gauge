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

    enum Kind: CaseIterable { case value, dotted, wrapping, bar, inlineBar, disclosure, closed, related }

    @ViewBuilder private func row(_ kind: Kind, name: String) -> some View {
        switch kind {
        case .value: ValueRow(label: name, value: Self.value)
        case .dotted: ValueRow(label: name, value: Self.value, dot: .clear)
        case .wrapping: ValueRow(label: name, value: Self.value, wraps: true)
        case .bar: BarRow(name: name, value: Self.value, fraction: nil, color: .clear) { Text(verbatim: "") }
        case .inlineBar: BarRow(inline: name, value: Self.value, fraction: nil, color: .clear)
        case .disclosure, .closed:
            DisclosureRow(id: "row", canOpen: kind == .disclosure, trailing: Self.value) {
                Text(verbatim: name)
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
        return image.colors(columns: 242..<292)
    }

    @Test(arguments: Kind.allCases)
    func aLongNameNeverCutsTheValue(_ kind: Kind) throws {
        let short = try valuePixels(kind, name: "A")
        #expect(short.contains { ($0?.alphaComponent ?? 0) > 0.5 })
        #expect(try valuePixels(kind, name: Self.longName) == short)
    }

    @Test func everyRowEndsAtTheSameEdge() throws {
        let summary = RelatedSummary(title: "GPU", symbolName: "gauge.gpu", value: Self.value)
        let edges = try Kind.allCases.map { kind in
            let view = row(kind, name: Self.longName).font(.callout)
                .environment(\.disclosureSelection, DisclosureSelection())
                .environment(\.relatedModules, RelatedModulesAction(summary: { _ in summary }, open: { _ in }))
            let image = try #require(ViewRenderer.image(of: view, width: 292, isDark: false))
            // The first line of text; the related module's is inside its section.
            let lines = kind == .related ? 9..<24 : 0..<14
            return try #require(image.drawnColumns(in: 100...291, rows: lines, above: 0.3)).upperBound
        }
        #expect(Set(edges).count == 1, "\(edges)")
    }

    // MARK: A bar beside its name

    /// Where the bars of rows with these names start in a dropdown, in points, top to bottom.
    private func barStarts(_ names: [String]) async throws -> [CGFloat] {
        let view = HostedView(
            DropdownContainer {
                EmptyView()
            } content: {
                ForEach(names, id: \.self) { name in
                    BarRow(inline: name, value: "80%", fraction: 1, color: .red).frame(height: 20)
                }
            })
        let image = try #require(try await view.picture())
        let top = image.size.height - CGFloat(names.count * 20)
        return try names.indices.map { index in
            let y = top + CGFloat(index * 20) + 10
            return try #require(
                stride(from: 0, to: 320, by: 0.5).first { x in
                    image.color(x: x, y: y).map { $0.redComponent > 0.8 && $0.greenComponent < 0.5 } ?? false
                })
        }
    }

    private func width(of name: String) -> CGFloat {
        NSHostingView(rootView: Text(verbatim: name).font(.callout).fixedSize()).fittingSize.width
    }

    @Test func barsStartInOneColumnUnderEachOther() async throws {
        let starts = try await barStarts(["Left", "Right", "Case"])
        #expect(Set(starts).count == 1)
        #expect(abs(starts[0] - (14 + 292 * 0.2)) <= 1)
    }

    /// "Battery" is longer in other languages, and a name cut short says nothing.
    @Test func theColumnIsAsWideAsTheWidestName() async throws {
        let long = "Linker Ohrhörer"
        let starts = try await barStarts(["Left", long, "Case"])
        #expect(Set(starts).count == 1, "\(starts)")
        #expect(starts[0] >= 14 + width(of: long) + 7)
    }

    @Test func anEndlessNameLeavesRoomForTheBar() async throws {
        let starts = try await barStarts(["Left", Self.longName])
        #expect(starts[0] <= 14 + 292 * 0.5)
    }

    // MARK: Two readings on one line

    /// The widths two readings take, and whether the first one's label is drawn in full.
    private func isDownloadedCut(_ value: String, uploaded: String) throws -> Bool {
        func label(_ view: some View) throws -> [NSColor?] {
            let image = try #require(ViewRenderer.image(of: view.font(.callout), width: 292, isDark: false))
            return image.colors(columns: 0..<70)
        }
        let whole = try label(ValueRow(label: "Downloaded", value: "1 B"))
        return try label(PairRow(("Downloaded", value), ("Uploaded", uploaded))) != whole
    }

    @Test(arguments: ["18.24 GB", "118.2 GB", "118.24 GB", "999.99 MB"])
    func ordinaryTotalsLeaveTheLabelWhole(value: String) throws {
        #expect(try !isDownloadedCut(value, uploaded: "2.4 GB"))
        #expect(try !isDownloadedCut(value, uploaded: "999.99 MB"))
    }

    /// Pairs under each other line up as long as both fit in half the width.
    @Test func theFirstOfTwoReadingsEndsInTheMiddle() throws {
        let edges = try ["9 °C", "62 °C", "118.2 GB"].map { value in
            let view = PairRow(("Die", value), ("Die", "1")).font(.callout)
            let image = try #require(ViewRenderer.image(of: view, width: 292, isDark: false))
            return try #require(image.drawnColumns(in: 40...145, above: 0.3)).upperBound
        }
        #expect(Set(edges).count == 1, "\(edges)")
    }

    /// For a group with an odd count: the last one stands in the first column.
    @Test func theSecondReadingCanBeLeftOut() throws {
        let view = PairRow(("CPU die 13", "62 °C")).font(.callout)
        let image = try #require(ViewRenderer.image(of: view, width: 292, isDark: false))
        #expect(image.drawnColumns(in: 146...291) == nil)
        #expect(image.drawnColumns(in: 0...145) != nil)
    }

    // MARK: Wrapping and loading

    /// A long label gives way to a value that fits on one line; only longer ones wrap.
    @Test func aLongLabelDoesNotWrapAnAddress() {
        func height(_ label: String, _ value: String) -> CGFloat {
            let row = ValueRow(label: label, value: value, wraps: true).font(.callout)
            return NSHostingView(rootView: row.frame(width: 292)).fittingSize.height
        }
        let label = "USB 10/100/1000 LAN Thunderbolt Bridge"
        #expect(height(label, "192.168.1.42") == height("IP", "192.168.1.42"))
        #expect(height(label, "2405:201:201c:5258:6:40ad:b56e:9ade") == height("IP", "192.168.1.42") * 2)
    }

    @Test func aLongValueWrapsWhenAsked() {
        let address = "2405:201:201c:5258:6:40ad:b56e:9ade:ffff:ffff"
        func height(wraps: Bool) -> CGFloat {
            NSHostingView(rootView: ValueRow(label: "IPv6 address", value: address, wraps: wraps).frame(width: 292))
                .fittingSize.height
        }
        #expect(height(wraps: true) > height(wraps: false) * 1.5)
    }

    /// Network's address, which opens to more.
    @Test func aRowThatOpensCanWrapToo() async throws {
        let address = "fe80:0000:0000:0000:0c1f:9aff:fe3b:12d4%en0"
        func height(wraps: Bool) -> CGFloat {
            let row = DisclosureRow(id: "address", wraps: wraps, trailing: address) {
                Text(verbatim: "Local IP address")
            } detail: {
                EmptyView()
            }
            return NSHostingView(
                rootView: row.environment(\.disclosureSelection, DisclosureSelection()).frame(width: 292)
            )
            .fittingSize.height
        }
        #expect(height(wraps: true) > height(wraps: false) + 10)
        // With a view in place of the text.
        let row = DisclosureRow(id: "speeds", wraps: true) {
            Text(verbatim: "Wi-Fi")
        } trailing: {
            Text(verbatim: address + address)
        } detail: {
            EmptyView()
        }
        #expect(NSHostingView(rootView: row.frame(width: 292)).fittingSize.height > height(wraps: false) + 10)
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
            opening(nil)
            opening(LoadState.loading.text(nil))
            opening(LoadState.unavailable.text(nil))
            WarningLabel(Text(verbatim: "Couldn't mute."))
        }
        let elements = try await HostedView(view).elements()
        #expect(
            elements.map(\.spoken) == [
                "Used, 8 GB", "Swap, No data", "Router, Loading", "Backup, 140 GB free, External", "Eject",
                "Fan 1, 1,860 rpm", "Downloaded, 18.2 GB", "Uploaded, No data", "CPU, No data, Collapsed",
                "CPU, Loading, Collapsed", "CPU, No data, Collapsed", "Couldn't mute.",
            ])
    }

    private func opening(_ value: String?) -> some View {
        DisclosureRow(id: "cpu", trailing: value) {
            Text(verbatim: "CPU")
        } detail: {
            EmptyView()
        }
        .environment(\.disclosureSelection, DisclosureSelection())
    }

    /// Gauge's own symbols aren't SF Symbols, and drew nothing.
    @Test func gaugesOwnSymbolsAreDrawnToo() throws {
        let command = DropdownMenuItem(id: "a", title: "Open", symbolName: "gauge.gpu") {}
        let views: [(AnyView, ClosedRange<Int>)] = [
            (
                AnyView(
                    DropdownHeader(title: "GPU", context: nil, value: nil, unit: nil)
                        .environment(\.dropdownCommand, command)), 0...25
            ),
            (AnyView(BarRow(name: "", value: "", fraction: nil, color: .clear, symbolName: "gauge.gpu")), 0...17),
            (
                AnyView(
                    OverviewSection(rows: [.init(id: "a", symbolName: "gauge.gpu", value: "", label: "")]) {
                        Color.clear.frame(height: 40)
                    }), 134...160
            ),
        ]
        for (view, columns) in views {
            let image = try #require(ViewRenderer.image(of: view, width: 292, isDark: false))
            #expect(image.drawnColumns(in: columns, above: 0.2) != nil)
        }
    }

    @Test func aSectionShowsItsContentOnlyWhenReady() async throws {
        func spoken(_ state: LoadState) async throws -> [String] {
            try await HostedView(LoadStateView(state) { Text(verbatim: "Rows") }).elements().map(\.spoken)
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
