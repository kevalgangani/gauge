import AppKit
import SwiftUI
import Testing

@testable import GaugeUI

/// Pins that a view shown as a picture of itself, such as a dropdown previewed in Settings, watches
/// the pointer no more: `allowsHitTesting(_:)` alone doesn't stop AppKit's tracking areas.
@Suite @MainActor struct PictureTests {
    @Test func aPictureDoesNotFollowThePointer() throws {
        #expect(try trackingAreas(of: Tracked()) == 1)
        #expect(try trackingAreas(of: Tracked().asPicture()) == 0)
    }

    private func trackingAreas(of view: some View) throws -> Int {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 100, height: 40), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let host = NSHostingView(rootView: view)
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        let tracker = try #require(tracker(in: host))
        tracker.updateTrackingAreas()
        return tracker.trackingAreas.count
    }

    private func tracker(in view: NSView) -> HoverTracker.TrackingView? {
        for view in view.subviews {
            if let tracker = view as? HoverTracker.TrackingView ?? tracker(in: view) { return tracker }
        }
        return nil
    }
}

private struct Tracked: View {
    var body: some View {
        Color.gray.frame(width: 100, height: 40).background { HoverTracker { _, _ in } }
    }
}
