import Foundation
import Testing

@testable import GaugeCore

struct RateTextTests {
    private let english = Locale(identifier: "en_US")

    @Test func aBitRateAndItsUnitAloneComeFromTheSameText() {
        let expected: [(BitRateUnit, String)] = [(.kilobits, "kbps"), (.megabits, "Mbps"), (.gigabits, "Gbps")]
        for (unit, symbol) in expected {
            #expect(unit.text("12", locale: english) == "12 \(symbol)")
            #expect(unit.symbol(locale: english) == symbol)
        }
    }

    @Test func aByteRateIsAByteCountPerSecond() {
        #expect(RateText.perSecond("12 kB", locale: english) == "12 kB/s")
        #expect(RateText.byteSymbol(.kilobytes, locale: english) == "kB/s")
        #expect(RateText.byteSymbol(.megabytes, locale: english) == "MB/s")
        #expect(RateText.byteSymbol(.megabytes, locale: Locale(identifier: "fr_FR")) == "Mo/s")
    }
}
