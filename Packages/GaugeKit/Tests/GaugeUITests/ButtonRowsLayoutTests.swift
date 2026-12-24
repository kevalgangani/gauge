import Testing

@testable import GaugeUI

@Suite struct ButtonRowsLayoutTests {
    @Test func buttonsThatFitStayOnOneLine() {
        #expect(ButtonRowsLayout.lines([60, 60, 60, 60], in: 258, spacing: 6) == [0..<4])
    }

    @Test func buttonsThatDoNotFitGoOntoLinesOfMuchTheSameNumber() {
        #expect(ButtonRowsLayout.lines([60, 120, 60, 100], in: 292, spacing: 6) == [0..<2, 2..<4])
        #expect(ButtonRowsLayout.lines([120, 120, 90], in: 292, spacing: 6) == [0..<2, 2..<3])
    }

    @Test func aButtonTooWideForAnyLineHasOneToItself() {
        #expect(ButtonRowsLayout.lines([300, 50], in: 292, spacing: 6) == [0..<1, 1..<2])
        #expect(ButtonRowsLayout.lines([300], in: 292, spacing: 6) == [0..<1])
        #expect(ButtonRowsLayout.lines([], in: 292, spacing: 6) == [])
    }
}
