import GaugeCore
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

/// Every module's own dropdown, on the made-up Mac, to look at: dropdown-<module>-{light,dark}.png, and
/// those of the other Macs as dropdown-<module>-<mac>.
@Suite(.serialized) @MainActor struct DropdownPicturesTests {
    @Test(.enabled(if: ViewRenderer.writes)) func pictures() async throws {
        for mac in MadeUpModules.Mac.allCases {
            let modules = await MadeUpModules(mac, samples: 300)
            for feature in modules.all {
                let name = "dropdown-\(feature.featureID.rawValue)" + (mac == .fine ? "" : "-\(mac)")
                feature.detailDidOpen()
                defer { feature.detailDidClose() }
                try await Task.sleep(for: .milliseconds(200))
                let view = feature.detailView.background(Color(nsColor: .windowBackgroundColor))
                try ViewRenderer.write(view, named: name, width: 320)
            }
        }
    }
}
