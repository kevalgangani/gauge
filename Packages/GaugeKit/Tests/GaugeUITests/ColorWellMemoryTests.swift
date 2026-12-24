import AppKit
import GaugeCore
import SwiftUI
import Testing

@testable import GaugeUI

/// macOS makes the Colours window when it is first asked for, and that takes hundreds of megabytes.
@Suite @MainActor struct ColorWellMemoryTests {
    @Test func aWellNobodyUsedMakesNoColoursWindow() async throws {
        // Another test may have opened it: then there is nothing left to see here.
        guard !NSColorPanel.sharedColorPanelExists else { return }
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let host = NSHostingView(rootView: AnyView(ColorWell("CPU", color: .constant(nil), standard: .blue)))
        window.contentView = host
        host.layoutSubtreeIfNeeded()
        host.rootView = AnyView(EmptyView())
        host.layoutSubtreeIfNeeded()
        try await Task.sleep(for: .milliseconds(100))
        #expect(!NSColorPanel.sharedColorPanelExists)
    }
}
