import AppKit
import GaugeTestSupport
import GaugeUI
import SwiftUI
import Testing

@testable import SoundFeature

/// Sound's dropdown in the README and on the website, on a made-up Mac. See scripts/draw-docs-pictures.py.
@Suite(.serialized) @MainActor struct SoundPicture {
    @Test func dropdown() throws {
        let sound = SampleSound()
        let view = sound.dropdown
            .environment(\.dropdownCommand, sound.monitor.menuItems.first)
            .environment(\.openModuleSettings) {}
            .environment(\.dropdownVisibleHeight, 2_000)
            .environment(\.disclosureSelection, DisclosureSelection())
            // macOS's sliders ask for a little more height than they then take.
            .frame(maxHeight: .infinity, alignment: .top)
            .background(Color(nsColor: .windowBackgroundColor))
        for isDark in [false, true] {
            let picture = ViewRenderer.image(of: view, width: 320, isDark: isDark)
            try ViewRenderer.save(
                PictureFrame.framed(picture, corners: 13, isDark: isDark), named: "dropdown-sound", isDark: isDark)
        }
    }
}
