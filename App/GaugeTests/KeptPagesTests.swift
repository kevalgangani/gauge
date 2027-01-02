import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import Gauge

/// Pins that a Settings page is built once and rests while another one is open.
@MainActor
@Suite(.showsNothing, .serialized)
struct KeptPagesTests {
    @Test func goingBackToAPageDoesNotBuildItAgain() async throws {
        let state = PagesState(open: "one", all: ["one", "two"])
        let window = window(state)
        defer { window.close() }
        for id in ["two", "one", "two", "one"] {
            state.open = id
            try await Task.sleep(for: .milliseconds(50))
            #expect(shown(in: window) == [id])
        }
        #expect(state.built == ["one": 1, "two": 1])
    }

    @Test func thePagesOneMayOpenNextAreBuiltInAdvance() async throws {
        let state = PagesState(open: "one", all: ["one", "two", "three"])
        let window = window(state)
        defer { window.close() }
        #expect(state.built == ["one": 1])
        #expect(await waitUntil { state.built == ["one": 1, "two": 1, "three": 1] })
        #expect(shown(in: window) == ["one"])
    }

    @Test func aClosedWindowKeepsOnlyTheOpenPage() async throws {
        let state = PagesState(open: "one", all: ["one", "two"])
        let window = window(state)
        defer { window.close() }
        #expect(await waitUntil { state.built["two"] == 1 })
        let pages = try #require(window.contentView?.firstPages)
        #expect(pages.subviews.count == 2)
        window.orderOut(nil)
        #expect(pages.subviews.count == 1)
        window.orderFrontRegardless()
        #expect(await waitUntil { pages.subviews.count == 2 })
        #expect(shown(in: window) == ["one"])
        #expect(state.built["one"] == 1)
    }

    /// Another module's pages take the place of those that were kept, which are really gone then.
    @Test func pagesThatNoLongerBelongToTheOpenOneGo() async throws {
        let state = PagesState(open: "one", all: ["one", "two"])
        let window = window(state)
        defer { window.close() }
        let pages = try #require(window.contentView?.firstPages)
        #expect(await waitUntil { pages.subviews.count == 2 })
        let old = pages.subviews.map { Weak(view: $0) }
        state.open = "three"
        state.all = ["three", "four"]
        #expect(await waitUntil { state.built["four"] == 1 && pages.subviews.count == 2 })
        #expect(shown(in: window) == ["three"])
        #expect(await waitUntil { old.allSatisfy { $0.view == nil } })
    }

    /// The pages follow the window's size, a hidden one when it is shown.
    @Test func aPageIsAsLargeAsItsPlace() async throws {
        let state = PagesState(open: "one", all: ["one", "two"])
        let window = window(state)
        defer { window.close() }
        state.open = "two"
        try await Task.sleep(for: .milliseconds(50))
        window.setContentSize(NSSize(width: 300, height: 250))
        #expect(await waitUntil { state.size["two"] == CGSize(width: 300, height: 250) })
        #expect(state.size["one"] == CGSize(width: 200, height: 100))
        state.open = "one"
        #expect(await waitUntil { state.size["one"] == CGSize(width: 300, height: 250) })
    }

    private func window(_ state: PagesState) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        let host = NSHostingView(rootView: Pages(state: state))
        host.sizingOptions = []
        window.contentView = host
        window.orderFrontRegardless()
        host.layoutSubtreeIfNeeded()
        return window
    }

    /// The pages that VoiceOver reads.
    private func shown(in window: NSWindow) -> [String] {
        AccessibilityElement(of: window).all.map(\.text).filter { $0.hasPrefix("page ") }
            .map { String($0.dropFirst(5)) }
    }
}

@MainActor @Observable
private final class PagesState {
    var open: String
    var all: [String]
    @ObservationIgnored var built: [String: Int] = [:]
    @ObservationIgnored var size: [String: CGSize] = [:]

    init(open: String, all: [String] = []) {
        self.open = open
        self.all = all
    }
}

private struct Weak {
    weak var view: NSView?
}

private struct Pages: View {
    let state: PagesState

    var body: some View {
        KeptPages(open: state.open, all: state.all) { TestPage(state: state, id: $0) }
    }
}

private struct TestPage: View {
    let state: PagesState
    let id: String

    var body: some View {
        ZStack {
            Color.clear
            Text(verbatim: "page \(id)")
        }
        .background { BuildCounter { state.built[id, default: 0] += 1 } }
        .onGeometryChange(for: CGSize.self, of: \.size) { state.size[id] = $0 }
    }
}

private struct BuildCounter: NSViewRepresentable {
    let count: () -> Void

    func makeNSView(context: Context) -> NSView {
        count()
        return NSView()
    }

    func updateNSView(_ view: NSView, context: Context) {}
}

extension NSView {
    fileprivate var firstPages: NSView? {
        self is KeptPagesView<String, TestPage> ? self : subviews.lazy.compactMap(\.firstPages).first
    }
}
