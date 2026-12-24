import Foundation

/// The unit rates are shown in, chosen in Network Options. Stored raw values never change.
enum RateUnit: String, CaseIterable, Sendable {
    /// kB/s, MB/s or GB/s, whichever fits the rate.
    case automatic
    /// Always kB/s.
    case kilobytes
    /// Always MB/s.
    case megabytes
    /// kbps, Mbps or Gbps, whichever fits the rate: bits, as internet plans are sold.
    case bitsAutomatic
    /// Always Mbps.
    case megabits
}

/// How rates are written: the unit and the number of decimal places.
struct RateFormatOptions: Equatable, Sendable {
    /// The unit.
    var unit: RateUnit
    /// Decimal places, 0 to 2; `nil` picks them per rate, as Gauge always has.
    var decimals: Int?

    /// Today's format: an automatic unit with at most three significant digits.
    static let standard = RateFormatOptions(unit: .automatic, decimals: nil)
    /// The same in bits.
    static let bits = RateFormatOptions(unit: .bitsAutomatic, decimals: nil)
}

/// Formats network rates and totals with decimal (base-1000) units.
enum RateFormat {
    private static let placeholder = "—"
    private static let bytesPerKilobyte = 1_000.0
    private static let perSecondSuffix = "/s"

    /// A byte rate with at most three significant digits below 1 MB/s, such as "1.2 kB/s",
    /// "12 kB/s" or "123 kB/s", then "1 MB/s", "12.3 MB/s" or "1.23 GB/s". Rates under
    /// 1 kB/s show "0 kB/s", so the menu bar never flickers through single bytes. Negative
    /// input shows as zero; non-finite input yields "—".
    ///
    /// With other `options`, the rate is written in the chosen unit (an automatic one is the
    /// largest of kB/s, MB/s and GB/s, or of kbps, Mbps and Gbps, that keeps it at least 1)
    /// with the chosen decimals. Without chosen decimals, a fixed unit shows one below 10 and
    /// none from 10, and an automatic one in bits at most three digits: "1.2 kbps",
    /// "940 kbps", "94.3 Mbps", "1.25 Gbps".
    static func rate(
        _ bytesPerSecond: Double, options: RateFormatOptions = .standard, locale: Locale = .autoupdatingCurrent
    ) -> String {
        guard bytesPerSecond.isFinite else { return placeholder }
        guard options != .standard else { return standardRate(bytesPerSecond, locale: locale) }
        let bytes = max(bytesPerSecond, 0)
        let unit = unit(for: bytes, options: options)
        let value = bytes / unit.bytes
        if options == .bits, value < smallestShownKilobytes {
            // Like "0 kB/s": the menu bar never flickers through single bits.
            return text(0, unit: unit, decimals: 0, locale: locale)
        }
        let decimals = options.decimals ?? automaticDecimals(value, unit: unit, rateUnit: options.unit)
        return text(value, unit: unit, decimals: decimals, locale: locale)
    }

    private static func text(_ value: Double, unit: Unit, decimals: Int, locale: Locale) -> String {
        switch unit.name {
        case .storage(let storage):
            return measurement(value, unit: storage, fractionLength: decimals, locale: locale)
        case .bits(let symbol):
            // Foundation only has "Mb"; rates in bits are written "Mbps", as speeds are sold.
            let number = value.formatted(.number.precision(.fractionLength(decimals)).locale(locale))
            return "\(number) \(symbol)"
        }
    }

    /// How a rate unit is written.
    private enum UnitName {
        /// A byte unit Foundation names.
        case storage(UnitInformationStorage)
        /// A bit rate's symbol, such as "Mbps".
        case bits(String)
    }

    /// A rate unit with its size in bytes.
    private struct Unit {
        let name: UnitName
        let bytes: Double
    }

    private static let kilobyte = Unit(name: .storage(.kilobytes), bytes: 1e3)
    private static let megabyte = Unit(name: .storage(.megabytes), bytes: 1e6)
    private static let gigabyte = Unit(name: .storage(.gigabytes), bytes: 1e9)
    private static let kilobit = Unit(name: .bits("kbps"), bytes: 1e3 / 8)
    // not a text: a unit's symbol.
    private static let megabit = Unit(name: .bits("Mbps"), bytes: 1e6 / 8)
    // not a text: a unit's symbol.
    private static let gigabit = Unit(name: .bits("Gbps"), bytes: 1e9 / 8)

    private static func unit(for bytes: Double, options: RateFormatOptions) -> Unit {
        switch options.unit {
        case .kilobytes: return kilobyte
        case .megabytes: return megabyte
        case .megabits: return megabit
        case .automatic:
            return largest(of: [kilobyte, megabyte, gigabyte], for: bytes, decimals: options.decimals)
        case .bitsAutomatic:
            return largest(of: [kilobit, megabit, gigabit], for: bytes, decimals: options.decimals)
        }
    }

    /// The first of `units`, smallest first, whose rounded value stays under 1,000; else the last.
    private static func largest(of units: [Unit], for bytes: Double, decimals: Int?) -> Unit {
        let roundingHalf = 0.5 / pow(10, Double(decimals ?? 0))
        return units.first { bytes / $0.bytes < 1_000 - roundingHalf } ?? units[units.count - 1]
    }

    /// The decimals of `value` when none are chosen; see ``rate(_:options:locale:)``.
    private static func automaticDecimals(_ value: Double, unit: Unit, rateUnit: RateUnit) -> Int {
        guard rateUnit == .bitsAutomatic else { return value < 9.95 ? 1 : 0 }
        switch unit.bytes {
        case kilobit.bytes: return value < 9.95 ? 1 : 0
        case megabit.bytes: return value < 99.95 ? 1 : 0
        default: return value < 9.995 ? 2 : value < 99.95 ? 1 : 0
        }
    }

    private static func measurement(
        _ value: Double, unit: UnitInformationStorage, fractionLength: Int, locale: Locale
    ) -> String {
        let style = Measurement<UnitInformationStorage>.FormatStyle(
            width: .abbreviated, usage: .asProvided,
            numberFormatStyle: .number.precision(.fractionLength(fractionLength)))
        return Measurement(value: value, unit: unit).formatted(style.locale(locale)) + perSecondSuffix
    }

    /// Today's format; see ``rate(_:options:locale:)``.
    private static func standardRate(_ bytesPerSecond: Double, locale: Locale) -> String {
        let kilobytes = max(bytesPerSecond, 0) / bytesPerKilobyte
        if kilobytes < smallestShownKilobytes {
            return kilobyteRate(0, fractionLength: 0, locale: locale)
        }
        if kilobytes < 9.95 {
            return kilobyteRate(kilobytes, fractionLength: 1, locale: locale)
        }
        if kilobytes < 999.5 {
            return kilobyteRate(kilobytes, fractionLength: 0, locale: locale)
        }
        guard let bytes = Int64(exactly: (kilobytes * bytesPerKilobyte).rounded()) else { return placeholder }
        return byteStyle(locale).format(bytes) + perSecondSuffix
    }

    /// The widest rates the menu bar usually shows, "999 kB/s" and "99.9 MB/s", or
    /// "999 kbps", "99.9 Mbps" and "999 Mbps" in bits: the network item's rate column is
    /// sized for them so it keeps one width.
    static func steadyWidthTexts(
        options: RateFormatOptions = .standard, locale: Locale = .autoupdatingCurrent
    ) -> [String] {
        let widest: [Double] =
            switch options.unit {
            case .automatic, .kilobytes, .megabytes: [999_000, 99_900_000]
            case .bitsAutomatic, .megabits: [999 * kilobit.bytes, 99.9 * megabit.bytes, 999 * megabit.bytes]
            }
        return widest.map { rate($0, options: options, locale: locale) }
    }

    /// Below this many kB/s (or kbps) a rate shows as "0 kB/s"; from it, as "1.0 kB/s".
    private static let smallestShownKilobytes = 0.95

    private static func kilobyteRate(_ kilobytes: Double, fractionLength: Int, locale: Locale) -> String {
        measurement(kilobytes, unit: .kilobytes, fractionLength: fractionLength, locale: locale)
    }

    /// A byte count such as "3 MB".
    static func total(_ bytes: UInt64, locale: Locale = .autoupdatingCurrent) -> String {
        byteStyle(locale).format(Int64(clamping: bytes))
    }

    private static func byteStyle(_ locale: Locale) -> ByteCountFormatStyle {
        ByteCountFormatStyle(
            style: .decimal, allowedUnits: .all, spellsOutZero: false, includesActualByteCount: false, locale: locale)
    }
}
