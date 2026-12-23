import Testing

@testable import GaugeCore

@Suite struct MenuBarStyleTests {
    @Test func rawValuesStayStable() {
        #expect(
            MenuBarStyle.allCases.map(\.rawValue) == [
                "value", "labelValue", "graph", "ring", "bar", "histogram", "text", "stack",
            ])
        #expect(MenuBarStyle(rawValue: "value") == .value)
        #expect(MenuBarStyle.text.rawValue == "text" && MenuBarStyle.stack.rawValue == "stack")
        #expect(MenuBarStyle.allCases.filter(\.showsOptionalValue) == [.graph, .ring, .bar, .histogram])
    }

    /// Text and Stack are offered only by items that ask for them.
    @Test func theStandardStylesAreTheSixEveryItemCanDraw() {
        #expect(MenuBarStyle.standard == [.value, .labelValue, .graph, .ring, .bar, .histogram])
    }
}
