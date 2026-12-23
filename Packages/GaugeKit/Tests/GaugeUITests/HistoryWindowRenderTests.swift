import AppKit
import GaugeCore
import GaugeTestSupport
import SwiftUI
import Testing

@testable import GaugeUI

/// Renders the history window with fake data. Set GAUGE_RENDER_DIR to also write
/// history-window-{hour,month}-{light,dark}.png there for a visual check.
@Suite @MainActor struct HistoryWindowRenderTests {
    @Test(arguments: [HistoryRange.hour, .month], [ColorScheme.light, .dark])
    func rendersWithAGap(range: HistoryRange, scheme: ColorScheme) throws {
        let view = HistoryPreviewData.window(range)
            .frame(width: 600, height: 520)
            .background(Color(nsColor: .windowBackgroundColor))
        let image = try #require(
            ViewRenderer.image(of: view, width: 600, height: 520, isDark: scheme == .dark))
        #expect(image.size.width == 600)
        // Both appearances are written at once.
        if scheme == .light {
            let name = "history-window-\(range == .hour ? "hour" : "month")"
            try ViewRenderer.write(view, named: name, width: 600, height: 520)
        }
    }
}
