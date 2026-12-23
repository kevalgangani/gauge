import Foundation
import Testing

@testable import NetworkFeature

@Suite struct RateFormatTests {
    private let en = Locale(identifier: "en_US")

    @Test func ratesFormatInKilobytesAndUp() {
        #expect(RateFormat.rate(0, locale: en) == "0 kB/s")
        #expect(RateFormat.rate(400, locale: en) == "0 kB/s")
        #expect(RateFormat.rate(12_345, locale: en) == "12 kB/s")
        #expect(RateFormat.rate(99_900_000, locale: en) == "99.9 MB/s")
        #expect(RateFormat.rate(1_234_567_890, locale: en) == "1.23 GB/s")
        #expect(RateFormat.rate(.nan, locale: en) == "—")
        #expect(RateFormat.total(3_000_000, locale: en) == "3 MB")
    }

    /// At most three significant digits below 1 MB/s, so the text keeps one width.
    @Test(arguments: [
        (1_000.0, "1.0 kB/s"), (1_234, "1.2 kB/s"), (9_949, "9.9 kB/s"), (9_950, "10 kB/s"),
        (12_345, "12 kB/s"), (123_456, "123 kB/s"), (999_499, "999 kB/s"), (999_500, "1 MB/s"),
        (1_023_000, "1 MB/s"),
    ])
    func kilobyteRatesKeepThreeDigits(rate: Double, text: String) {
        #expect(RateFormat.rate(rate, locale: en) == text)
    }

    @Test func megabyteRatesKeepOneDecimal() {
        #expect(RateFormat.rate(12_345_678, locale: en) == "12.3 MB/s")
        #expect(RateFormat.rate(123_456_789, locale: en) == "123.5 MB/s")
    }

    @Test func steadyWidthTextsAreTheWidestUsualRates() {
        #expect(RateFormat.steadyWidthTexts(locale: en) == ["999 kB/s", "99.9 MB/s"])
    }

    @Test func negativeRatesShowAsZero() {
        #expect(RateFormat.rate(-5, locale: en) == "0 kB/s")
    }

    @Test func theStandardOptionsKeepTodaysFormat() {
        for rate in [0.0, 1_234, 12_345, 999_500, 12_345_678, 1_234_567_890] {
            #expect(RateFormat.rate(rate, options: .standard, locale: en) == RateFormat.rate(rate, locale: en))
        }
    }

    @Test func kilobytesAlwaysInKilobytes() {
        let options = RateFormatOptions(unit: .kilobytes, decimals: nil)
        #expect(RateFormat.rate(1_234, options: options, locale: en) == "1.2 kB/s")
        #expect(RateFormat.rate(12_345_678, options: options, locale: en) == "12,346 kB/s")
        let two = RateFormatOptions(unit: .kilobytes, decimals: 2)
        #expect(RateFormat.rate(1_234, options: two, locale: en) == "1.23 kB/s")
    }

    @Test func megabytesAlwaysInMegabytes() {
        let options = RateFormatOptions(unit: .megabytes, decimals: nil)
        #expect(RateFormat.rate(12_345, options: options, locale: en) == "0.0 MB/s")
        #expect(RateFormat.rate(12_345_678, options: options, locale: en) == "12 MB/s")
        let two = RateFormatOptions(unit: .megabytes, decimals: 2)
        #expect(RateFormat.rate(12_345_678, options: two, locale: en) == "12.35 MB/s")
    }

    @Test func automaticUnitsWithChosenDecimals() {
        let none = RateFormatOptions(unit: .automatic, decimals: 0)
        #expect(RateFormat.rate(1_234, options: none, locale: en) == "1 kB/s")
        #expect(RateFormat.rate(12_345_678, options: none, locale: en) == "12 MB/s")
        let two = RateFormatOptions(unit: .automatic, decimals: 2)
        #expect(RateFormat.rate(12_346, options: two, locale: en) == "12.35 kB/s")
        #expect(RateFormat.rate(999_999, options: two, locale: en) == "1.00 MB/s")
        #expect(RateFormat.rate(1_234_567_890, options: two, locale: en) == "1.23 GB/s")
        #expect(RateFormat.rate(.infinity, options: two, locale: en) == "—")
    }

    @Test func steadyWidthsFollowTheOptions() {
        let options = RateFormatOptions(unit: .megabytes, decimals: 2)
        #expect(RateFormat.steadyWidthTexts(options: options, locale: en) == ["1.00 MB/s", "99.90 MB/s"])
        let bits = RateFormatOptions(unit: .bitsAutomatic, decimals: nil)
        #expect(RateFormat.steadyWidthTexts(options: bits, locale: en) == ["999 kbps", "99.9 Mbps", "999 Mbps"])
        let megabits = RateFormatOptions(unit: .megabits, decimals: 2)
        #expect(
            RateFormat.steadyWidthTexts(options: megabits, locale: en) == ["1.00 Mbps", "99.90 Mbps", "999.00 Mbps"])
    }

    /// Bytes per second in, bits per second out; at most three digits, and the next unit
    /// once the text would reach 1,000.
    @Test(arguments: [
        (0, "0 kbps"), (-5, "0 kbps"), (118, "0 kbps"), (119, "1.0 kbps"), (150, "1.2 kbps"), (1_243, "9.9 kbps"),
        (1_244, "10 kbps"), (117_500, "940 kbps"), (124_937, "999 kbps"), (124_938, "1.0 Mbps"),
        (1_250_000, "10.0 Mbps"), (12_493_000, "99.9 Mbps"), (12_494_000, "100 Mbps"), (124_937_000, "999 Mbps"),
        (124_938_000, "1.00 Gbps"), (156_250_000, "1.25 Gbps"), (1_250_000_000, "10.0 Gbps"),
        (12_500_000_000, "100 Gbps"),
    ])
    func automaticBitsKeepThreeDigits(rate: Double, text: String) {
        #expect(
            RateFormat.rate(rate, options: RateFormatOptions(unit: .bitsAutomatic, decimals: nil), locale: en) == text)
    }

    @Test func automaticBitsWithChosenDecimals() {
        let none = RateFormatOptions(unit: .bitsAutomatic, decimals: 0)
        #expect(RateFormat.rate(1_543_210, options: none, locale: en) == "12 Mbps")
        #expect(RateFormat.rate(124_938, options: none, locale: en) == "1 Mbps")
        let two = RateFormatOptions(unit: .bitsAutomatic, decimals: 2)
        #expect(RateFormat.rate(124_938, options: two, locale: en) == "999.50 kbps")
        #expect(RateFormat.rate(124_999.5, options: two, locale: en) == "1.00 Mbps")
        #expect(RateFormat.rate(.nan, options: two, locale: en) == "—")
    }

    @Test func megabitsAlwaysInMegabits() {
        let options = RateFormatOptions(unit: .megabits, decimals: nil)
        #expect(RateFormat.rate(1_000, options: options, locale: en) == "0.0 Mbps")
        #expect(RateFormat.rate(1_000_000, options: options, locale: en) == "8.0 Mbps")
        #expect(RateFormat.rate(12_345_678, options: options, locale: en) == "99 Mbps")
        #expect(RateFormat.rate(124_938_000, options: options, locale: en) == "1,000 Mbps")
        let two = RateFormatOptions(unit: .megabits, decimals: 2)
        #expect(RateFormat.rate(12_345_678, options: two, locale: en) == "98.77 Mbps")
    }

    @Test func bitRatesFollowTheLocalesNumbers() {
        let options = RateFormatOptions(unit: .bitsAutomatic, decimals: nil)
        #expect(RateFormat.rate(11_787_500, options: options, locale: Locale(identifier: "de_DE")) == "94,3 Mbps")
    }

    /// Stored raw values never change, and an older Gauge reads a newer one as Automatic.
    @Test func rawValuesNeverChange() {
        #expect(
            RateUnit.allCases.map(\.rawValue)
                == ["automatic", "kilobytes", "megabytes", "bitsAutomatic", "megabits"])
    }
}
