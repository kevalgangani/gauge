import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import ClipboardFeature

/// Pins that the panel and Settings let one choose a collection's color in the same way.
@MainActor
struct CollectionColorChoicesTests {
    @Test func bothDialogsHaveThePopUp() async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.open(with: "a")
            let model = harness.model
            model.dialog = .newCollection(for: [])
            let form = try #require(model.form)
            let summary = HistorySummary(recorder: model.recorder)
            #expect(form.color == summary.nextColor)
            let popUp = NSAccessibility.Role.popUpButton.rawValue
            for hosted in [
                HostedView(DialogBox(form: form), width: 420),
                HostedView(CollectionForm(subject: .new, summary: summary), width: 420),
            ] {
                let found = try await hosted.elements { $0.contains { $0.role == popUp } }
                #expect(found.first { $0.role == popUp }?.label == "Color")
            }
        }
    }

    /// In color, or a menu would show eight alike.
    @Test func eachHasItsDot() {
        for color in CollectionColor.allCases { #expect(color.dot?.isTemplate == false) }
    }

    @Test func aNewOneHasAColorThatNoneHas() {
        func have(_ colors: [CollectionColor]) -> [ClipCollection] {
            colors.enumerated().map { ClipCollection(id: Int64($0), name: "\($0)", color: $1) }
        }
        #expect(CollectionColor.next(after: []) == .red)
        #expect(CollectionColor.next(after: have([.red, .yellow])) == .orange)
        #expect(CollectionColor.next(after: have(CollectionColor.allCases + [.pink])) == .orange)
    }
}
