import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import GaugeUI

@Suite(.serialized, .survivesRunLoopStops) @MainActor struct BareSwitchTests {
    private final class State { var isOn = false }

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
