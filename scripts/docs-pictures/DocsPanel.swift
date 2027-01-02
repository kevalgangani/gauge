import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import ClipboardFeature

/// Clipboard's history in the README and on the website, with made-up items. See scripts/draw-docs-pictures.py.
@Suite(.serialized) @MainActor struct DocsPanel {
    private static let size = CGSize(width: 1_180, height: 338)

    /// A plain desktop, which shines through the panel.
    private struct Desktop: View {
        @Environment(\.colorScheme) private var scheme

        var body: some View {
            scheme == .dark ? Color(red: 0.16, green: 0.2, blue: 0.25) : Color(red: 0.85, green: 0.89, blue: 0.93)
        }
    }

    @Test func panel() async throws {
        try await PanelHarness.run { harness async throws in
            try await harness.fill(chartFrom: SampleClips.preview)
            await harness.open()
            // Windows look active only from the first picture of all on.
            try await WindowRenderer.write(Color.clear.frame(height: 10), named: "not-used", width: 10)
            for isDark in [false, true] {
                let window = DesktopWindow.make(PanelView(model: harness.model), Self.size, over: Desktop())
                defer { window.close() }
                try await WindowRenderer.write(window, named: "not-used", isDark: isDark)
                try ViewRenderer.save(
                    PictureFrame.framed(window, corners: 16, isDark: isDark),
                    named: "clipboard-panel", isDark: isDark)
            }
        }
    }
}
