import AppKit
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import ClipboardFeature

/// Pins that a text with many flag emoji in one line, which is slow to measure in some ways, doesn't keep Gauge busy
/// wherever a copied text or a name is shown. Judged by how the time grows, as the Mac may be busy.
@MainActor
@Suite(.serialized, .survivesRunLoopStops) struct ManyFlagsTests {
    nonisolated private static func flags(_ count: Int) -> String { String(repeating: "🇮🇳", count: count) }

    /// Makes `view` anew and draws it.
    private func draw(_ view: some View, width: CGFloat) {
        _ = ViewRenderer.image(of: NSHostingView(rootView: view.frame(width: width)))
    }

    private func expectLittle(
        _ small: Int = 400, _ large: Int = 1_600, sourceLocation: SourceLocation = #_sourceLocation,
        _ body: (String) throws -> Void
    ) rethrows {
        try expectLinearTime(small: small, large: large, sourceLocation: sourceLocation) { try body(Self.flags($0)) }
    }

    @Test(arguments: ["text", "link", "files", "image"]) func onACard(_ kind: String) throws {
        let kind = try #require(ClipKind(rawValue: kind))
        expectLittle { flags in
            var clip = SampleClips.clip(kind, flags)
            clip.imageText = flags
            draw(
                CardView(clip: clip, state: CardState(), matching: "🇮🇳", now: SampleClips.now),
                width: CardView.size.width)
        }
    }

    @Test func inTheNameOfACardAndOfItsCollection() {
        expectLittle { flags in
            var clip = SampleClips.clip(.text, "a")
            clip.name = flags
            draw(
                CardView(clip: clip, state: CardState(collection: flags), matching: "", now: SampleClips.now),
                width: CardView.size.width)
        }
    }

    @Test func inAListOfThePanel() {
        expectLittle { flags in
            let scroller = ListScroller()
            scroller.show(
                [ListPicker.Item(filter: .collection(1), name: flags, color: .mint)], .all, isMirrored: false)
        }
    }

    @Test func inTheQueue() async throws {
        try await QueueHarness.run { harness async throws in
            harness.queue.isOpen = true
            try await harness.add(Clips.text(Self.flags(400)), Clips.text(Self.flags(1_600)))
            let entries = harness.queue.entries
            try #require(entries.count == 2)
            expectLinearTime(small: 400, large: 1_600) { count in
                draw(QueueRow(queue: harness.queue, entry: entries[count == 400 ? 0 : 1], place: 0), width: 240)
            }
        }
    }

    /// A key in the editor, and then the drawing of what changed.
    private func type(in host: NSView, _ view: NSTextView) {
        view.insertText("a", replacementRange: NSRange(location: 0, length: 0))
        host.layoutSubtreeIfNeeded()
        _ = ViewRenderer.image(of: host)
    }

    @Test func inTheEditField() throws {
        var hosts: [Int: (NSView, NSTextView)] = [:]
        for count in [400, 1_600] {
            let host = NSHostingView(
                rootView: PlainText(text: Self.flags(count), label: "", isCode: false, onChange: { _ in })
                    .frame(width: 358, height: 124))
            host.frame.size = host.fittingSize
            host.layoutSubtreeIfNeeded()
            hosts[count] = (host, try #require(host.first(NSTextView.self)))
        }
        try expectLinearTime(small: 400, large: 1_600) { count in
            let (host, view) = try #require(hosts[count])
            type(in: host, view)
        }
    }
}
