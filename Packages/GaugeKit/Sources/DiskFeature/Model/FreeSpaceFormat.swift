import Foundation

/// Writes free space for the menu bar: at most three digits, such as "214 GB" or
/// "1.25 TB", in the decimal units Finder uses.
enum FreeSpaceFormat {
    /// A unit, its size in bytes, and below which values it shows two decimals or one.
    private struct Unit {
        let storage: UnitInformationStorage
        let bytes: Double
        let twoDecimalsBelow: Double
        let oneDecimalBelow: Double
    }

    /// Smallest first. The thresholds are where the shown text would round up to one digit more.
    private static let units = [
        Unit(storage: .megabytes, bytes: 1e6, twoDecimalsBelow: 0, oneDecimalBelow: 0),
        Unit(storage: .gigabytes, bytes: 1e9, twoDecimalsBelow: 0, oneDecimalBelow: 9.95),
        Unit(storage: .terabytes, bytes: 1e12, twoDecimalsBelow: 9.995, oneDecimalBelow: 99.95),
    ]

    /// `bytes` as text: whole megabytes, gigabytes with one decimal below 10, terabytes with
    /// two below 10 and one below 100. A value that would round to 1,000 of a unit is
    /// written in the next. Negative input shows as zero.
    static func text(_ bytes: Int64, locale: Locale = .autoupdatingCurrent) -> String {
        let amount = Double(max(bytes, 0))
        let unit = units.first { amount / $0.bytes < 999.5 } ?? units[units.count - 1]
        let value = amount / unit.bytes
        let decimals = value < unit.twoDecimalsBelow ? 2 : value < unit.oneDecimalBelow ? 1 : 0
        let style = Measurement<UnitInformationStorage>.FormatStyle(
            width: .abbreviated, usage: .asProvided,
            numberFormatStyle: .number.precision(.fractionLength(decimals)))
        return Measurement(value: value, unit: unit.storage).formatted(style.locale(locale))
    }

    /// The widest texts a volume of `totalBytes` can show, so its item keeps one width as
    /// space fills and frees; without a total, those of a volume under 1 TB.
    static func steadyWidthTexts(totalBytes: Int64?, locale: Locale = .autoupdatingCurrent) -> [String] {
        let total = totalBytes ?? 0
        var widest: [Int64] = [999_000_000, 999_000_000_000]
        if total >= 999_500_000_000 { widest.append(9_990_000_000_000) }
        if total >= 9_995_000_000_000 { widest.append(99_900_000_000_000) }
        return widest.map { text($0, locale: locale) }
    }
}
