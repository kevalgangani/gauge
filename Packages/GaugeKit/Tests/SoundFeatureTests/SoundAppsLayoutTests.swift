import AppKit
import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import SoundFeature

/// Pins that the list of apps keeps still while its rows open and close, and how its rows stand.
@Suite(.serialized, .survivesRunLoopStops) @MainActor struct SoundAppsLayoutTests {
    nonisolated private static let names = ["Music", "Safari", "Podcasts", "Discord"]

    /// With an app that has a second line, which a call app does.
    private let sound = SampleSound { _, apps in apps.add(31, app: "com.hnc.Discord", name: "Discord") }

    /// The dropdown with room below it, as the popover makes: one that has to scroll is built anew.
    private func dropdown(_ selection: DisclosureSelection) -> some View {
        VStack(spacing: 0) {
            sound.dropdown
            Spacer(minLength: 0)
        }
        .frame(height: 900)
        .environment(\.disclosureSelection, selection)
        .environment(\.dropdownVisibleHeight, 2_000)
    }

    /// Where each app's name starts, down from the top of the dropdown.
    private func tops(_ view: HostedView) async throws -> [CGFloat] {
        let all = try await view.elements()
        let top = try #require(all.first { $0.label == "Mute" }).frame.maxY
        return try Self.names.map { name in
            top - (try #require(all.first { $0.label.hasPrefix(name) && !$0.label.contains("volume") })).frame.maxY
        }
    }

    /// The views that turn the scroll wheel into volume. Each lives as long as its slider.
    private func trackers(_ view: HostedView) -> Set<ObjectIdentifier> {
        func all(_ view: NSView) -> [NSView] { [view] + view.subviews.flatMap(all) }
        let views = view.window.contentView.map(all) ?? []
        return Set(views.filter { $0 is HoverTracker.TrackingView }.map(ObjectIdentifier.init))
    }

    /// The rows above and the one that opens stay; those below move down together.
    @Test(arguments: names.indices) func openingARowMovesOnlyWhatIsBelow(index: Int) async throws {
        let selection = DisclosureSelection()
        let view = HostedView(dropdown(selection))
        let closed = try await tops(view)
        let id = try #require(sound.monitor.appAudio.apps.first { $0.name == Self.names[index] }).id
        selection.toggle(SoundAppRow.rowID(id))
        let open = try await tops(view)
        #expect(open[...index] == closed[...index], "\(open) \(closed)")
        let moved = zip(open, closed).dropFirst(index + 1).map { $0 - $1 }
        #expect(moved.allSatisfy { $0 > 40 } && Set(moved).count <= 1, "\(moved)")
        selection.close()
        #expect(try await tops(view) == closed)
    }

    /// Made anew, a slider would let go of the pointer and jump instead of moving.
    @Test func openingARowKeepsTheSliders() async throws {
        let selection = DisclosureSelection()
        let view = HostedView(dropdown(selection))
        _ = try await view.elements()
        let before = trackers(view)
        // Volume, microphone and three apps; those of the devices come on top.
        #expect(before.count >= 5)
        selection.toggle(SoundAppRow.rowID("com.apple.Safari"))
        #expect(try await view.elements().contains { $0.text == "Play through" })
        #expect(before.isSubset(of: trackers(view)))
    }

    /// A row with a second line doesn't pull the others apart.
    @Test func rowsWithOneLineStandAsCloseAsWithoutOthers() async throws {
        let distances = try await tops(HostedView(sound.dropdown))
        let alone = HostedView(SampleSound().dropdown)
        let all = try await alone.elements()
        let plain = try ["Music", "Safari"].map { name in
            try #require(all.first { $0.label.hasPrefix(name) && !$0.label.contains("volume") }).frame.maxY
        }
        #expect(distances[1] - distances[0] == plain[0] - plain[1])
        #expect(distances[2] - distances[1] == distances[1] - distances[0])
        #expect((27...29).contains(distances[1] - distances[0]), "\(distances)")
    }

    /// Some languages say "Muted" with a long word: the column grows, it doesn't draw over the slider.
    @Test func aLongWordInPlaceOfThePercentTakesItsOwnRoom() async throws {
        func width(_ text: String, inRow: Bool) async throws -> CGFloat {
            var width: CGFloat = 0
            let value = Text(verbatim: text).soundVolumeColumn()
                .onGeometryChange(for: CGFloat.self, of: \.size.width) { width = $0 }
            let view = NSHostingView(
                // As in a row: the label takes what is left beside the slider and the value.
                rootView: HStack(spacing: 8) {
                    HStack(spacing: 0) {
                        Text(verbatim: "Music")
                        Spacer(minLength: 0)
                    }
                    HStack(spacing: 8) {
                        Color.clear.frame(width: 104, height: 10)
                        if inRow { value } else { value.fixedSize() }
                    }
                })
            view.frame = NSRect(x: 0, y: 0, width: 292, height: 40)
            view.layoutSubtreeIfNeeded()
            for _ in 0..<200 where width == 0 { try await Task.sleep(for: .milliseconds(10)) }
            return width
        }
        let alone = try await width("Silenciado", inRow: false)
        #expect(alone > 44)
        #expect(try await width("Silenciado", inRow: true) == alone)
    }

    /// As on the board.
    @Test func thereAreNoLinesBetweenTheApps() throws {
        let section = SoundAppsSection(appAudio: sound.monitor.appAudio, sound: sound.monitor.model)
            .environment(\.disclosureSelection, DisclosureSelection())
        let image = try #require(ViewRenderer.image(of: section, width: 292, isDark: false))
        // The first is the edge of the section itself.
        #expect(image.hairlineRows.allSatisfy { $0 < 4 }, "\(image.hairlineRows)")
    }
}
