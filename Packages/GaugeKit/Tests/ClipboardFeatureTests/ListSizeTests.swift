import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import ClipboardFeature

/// Pins that the lists get the room they need, whenever macOS tells how much that is.
@MainActor
@Suite(.showsNothing, .serialized) struct ListSizeTests {
    @Observable final class Lists {
        var items = ListSizeTests.items(2)
    }

    private struct Row: View {
        let lists: Lists

        var body: some View {
            HStack { ListPicker(items: lists.items, chosen: .all) { _ in } }
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private nonisolated static func items(_ count: Int) -> [ListPicker.Item] {
        (0..<count).map { ListPicker.Item(filter: $0 == 0 ? .all : .collection(Int64($0)), name: "Collection \($0)") }
    }

    /// On macOS 27.0 the control can give its old size for a moment after it got other names.
    @Test(arguments: [4, 22]) func theyGrowThoughTheirSizeIsToldLate(count: Int) async throws {
        let lists = Lists()
        let host = NSHostingView(rootView: Row(lists: lists))
        host.frame = CGRect(x: 0, y: 0, width: 700, height: 60)
        host.layoutSubtreeIfNeeded()
        let control = try #require(host.first(NSSegmentedControl.self))
        let scroller = try #require(control.superview?.superview as? ListScroller)
        #expect(scroller.bounds.width == scroller.fullSize.width)
        try await Self.whileOld(control) {
            lists.items = Self.items(count)
            #expect(await waitUntil(each: host.layoutSubtreeIfNeeded) { control.segmentCount == count })
        }
        let room = min(scroller.fullSize.width, 700)
        let hasRoom = await waitUntil(timeout: .seconds(5), each: host.layoutSubtreeIfNeeded) {
            scroller.bounds.width == room
        }
        #expect(hasRoom)
        #expect(control.frame.width == control.intrinsicContentSize.width, "\(control.frame) in \(scroller.bounds)")
    }

    /// Has `control` give the size that it has now for as long as `body` runs.
    private static func whileOld(_ control: NSSegmentedControl, _ body: () async throws -> Void) async throws {
        typealias Getter = @convention(c) (NSSegmentedControl, Selector) -> CGSize
        let (getter, old) = (#selector(getter: NSView.intrinsicContentSize), control.intrinsicContentSize)
        let method = try #require(class_getInstanceMethod(NSSegmentedControl.self, getter))
        let real = method_getImplementation(method)
        let ask = unsafeBitCast(real, to: Getter.self)
        let answer: @convention(block) (NSSegmentedControl) -> CGSize = { [weak control] asked in
            asked === control ? old : ask(asked, getter)
        }
        method_setImplementation(method, imp_implementationWithBlock(answer))
        defer { method_setImplementation(method, real) }
        try await body()
    }
}
