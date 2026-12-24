import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import GaugeUI

@Suite(.serialized, .survivesRunLoopStops) @MainActor struct BareSwitchTests {
    private final class State { var isOn = false }

    /// On a selected row, which has the accent colour itself, the switch would only be its knob.
    @Test(arguments: [false, true])
    func itsTrackShowsOnASelectedRow(isDark: Bool) throws {
        let row = BareSwitch(Text(verbatim: "CPU"), isOn: .constant(true)).controlSize(.mini)
            .environment(\.backgroundProminence, .increased)
            .frame(width: 60, height: 30).background(Color(nsColor: .selectedContentBackgroundColor))
        let image = try #require(ViewRenderer.image(of: row, width: 60, height: 30, isDark: isDark))
        func light(_ x: CGFloat) throws -> CGFloat {
            let color = try #require(image.color(x: x, y: 15))
            return min(color.redComponent, color.greenComponent, color.blueComponent)
        }
        // The track's empty half is lighter than the row and darker than the knob.
        let track = try light(20)
        #expect(try track > light(3) + 0.25, "\(track)")
        #expect(track < 0.7, "\(track)")
    }

    /// With its label hidden, macOS lets VoiceOver read a switch but not press it.
    @Test func voiceOverReadsAndPressesIt() async throws {
        let state = State()
        let isOn = Binding {
            state.isOn
        } set: {
            state.isOn = $0
        }
        let view = HostedView(
            form: HStack {
                Text(verbatim: "Cores").accessibilityHidden(true)
                Spacer()
                BareSwitch(Text(verbatim: "Cores"), isOn: isOn).controlSize(.mini)
            })
        let switches = try await view.elements().filter { $0.role == NSAccessibility.Role.checkBox.rawValue }
        #expect(switches.map(\.label) == ["Cores"])
        let element = try #require(switches.first)
        #expect(element.text == "0" && element.canBePressed)
        element.press(until: { state.isOn })
        #expect(state.isOn)
        element.press(until: { !state.isOn })
        #expect(!state.isOn)
    }
}
