import AppKit
import SwiftUI
import Testing

@testable import GaugeUI

/// The reading the Combined dropdown shows beside a module's name: the dropdown header's own value.
@MainActor
@Suite struct DropdownHeadlineTests {
    private func texts(_ headline: DropdownHeadline?) -> [String]? { headline?.parts.map(\.text) }

    @Test func singleValueJoinsItsUnitLikeTheHeader() {
        #expect(texts(DropdownHeadline.single(value: "56", unit: "%")) == ["56%"])
        #expect(texts(DropdownHeadline.single(value: "49", unit: "°C")) == ["49°C"])
        #expect(texts(DropdownHeadline.single(value: "1,350", unit: "rpm")) == ["1,350 rpm"])
        #expect(texts(DropdownHeadline.single(value: "Muted", unit: nil)) == ["Muted"])
    }

    @Test func missingValueHasNoReading() {
        #expect(DropdownHeadline.single(value: nil, unit: "%") == nil)
        #expect(DropdownHeadline.stacked([]) == nil)
    }

    @Test func stackedValuesKeepTheirSymbols() {
        let headline = DropdownHeadline.stacked([
            .init(symbol: "arrow.down", label: "Download", value: "2 MB/s"),
            .init(symbol: "arrow.up", label: "Upload", value: "48 kB/s"),
        ])
        #expect(headline?.parts.map(\.symbol) == ["arrow.down", "arrow.up"])
        #expect(headline?.spokenText == "2 MB/s, 48 kB/s")
    }

    @Test func headerPublishesWhatItShows() {
        let memory = DropdownHeader(title: "Memory", context: "27 GB of 36 GB used", value: "75", unit: "%")
        #expect(texts(memory.headline) == ["75%"])
        let loading = DropdownHeader(title: "CPU", context: nil, value: nil, unit: "%", isLoading: true)
        #expect(loading.headline == nil)
    }

    /// The reading that reaches the Combined dropdown is the header's, whatever the first tile shows.
    @Test func summaryHidesTheHeaderButStillPublishesItsReading() {
        final class Box { var value: DropdownHeadline? }
        let box = Box()
        let view = DropdownContainer {
            DropdownHeader(title: "Memory", context: nil, value: "56", unit: "%")
        } content: {
            Text(verbatim: "Breakdown")
        }
        .environment(\.isDropdownSummary, true)
        .onPreferenceChange(DropdownHeadlineKey.self) { box.value = $0 }
        let host = NSHostingView(rootView: view)
        host.frame = CGRect(x: 0, y: 0, width: 300, height: 200)
        host.layoutSubtreeIfNeeded()
        #expect(texts(box.value) == ["56%"])
    }
}
