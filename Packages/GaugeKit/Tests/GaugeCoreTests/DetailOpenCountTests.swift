import Testing

@testable import GaugeCore

/// Pins when a module's detail counts as open while several views show it.
struct DetailOpenCountTests {
    @Test func itStaysOpenUntilItsLastViewCloses() {
        var details = DetailOpenCount()
        #expect(!details.isOpen)
        details.open()
        details.open()
        let first = details.close()
        #expect(!first && details.isOpen)
        let last = details.close()
        #expect(last && !details.isOpen)
    }

    @Test func aCloseWithoutAnOpenDoesNothing() {
        var details = DetailOpenCount()
        let unmatched = details.close()
        #expect(!unmatched && !details.isOpen)
        // It doesn't swallow the next open.
        details.open()
        #expect(details.isOpen)
        let last = details.close()
        #expect(last)
    }
}
