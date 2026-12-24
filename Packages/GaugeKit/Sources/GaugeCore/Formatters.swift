import Foundation

/// Unit used when displaying temperatures.
public enum TemperatureUnit: String, Sendable, CaseIterable {
    /// Degrees Celsius.
    case celsius
    /// Degrees Fahrenheit.
    case fahrenheit

    /// The unit's symbol, "°C" or "°F".
    public var symbol: String { foundationUnit.symbol }

    fileprivate var foundationUnit: UnitTemperature {
        switch self {
        case .celsius: .celsius
        case .fahrenheit: .fahrenheit
        }
    }
}

/// Thin wrappers over Foundation format styles for metric display values.
public enum Formatters {
    private static let placeholder = "—"

    /// Formats a 0...1 fraction as a whole percent; non-finite input yields "—".
    public static func percent(_ fraction: Double, locale: Locale = .autoupdatingCurrent) -> String {
        guard fraction.isFinite else { return placeholder }
        let clamped = min(max(fraction, 0), 1)
        return clamped.formatted(.percent.precision(.fractionLength(0)).locale(locale))
    }

    /// Converts a Celsius reading to `unit`. Every temperature shown goes through this, so
    /// the menu bar, rows and headers can't disagree.
    public static func convert(celsius: Double, to unit: TemperatureUnit) -> Double {
        Measurement(value: celsius, unit: UnitTemperature.celsius).converted(to: unit.foundationUnit).value
    }

    /// Formats a Celsius reading in the requested unit, rounded to whole degrees, always
    /// with the unit: "51°C" or "124°F" in en_US. (The `.narrow` width drops the F.)
    public static func temperature(
        celsius: Double, unit: TemperatureUnit, locale: Locale = .autoupdatingCurrent
    ) -> String {
        guard celsius.isFinite else { return placeholder }
        let measurement = Measurement(value: convert(celsius: celsius, to: unit), unit: unit.foundationUnit)
        return measurement.formatted(
            .measurement(
                width: .abbreviated, usage: .asProvided,
                numberFormatStyle: .number.precision(.fractionLength(0))
            ).locale(locale))
    }

    /// Formats a byte rate with decimal (base-1000) units and a "/s" suffix.
    ///
    /// Negative input is treated as zero; non-finite or out-of-range input yields "—".
    public static func bytesPerSecond(_ value: Double, locale: Locale = .autoupdatingCurrent)
        -> String
    {
        guard value.isFinite, let bytes = Int64(exactly: max(value, 0).rounded()) else {
            return placeholder
        }
        let style = ByteCountFormatStyle(
            style: .decimal, allowedUnits: .all, spellsOutZero: false, includesActualByteCount: false,
            locale: locale)
        return RateText.perSecond(style.format(bytes), locale: locale)
    }

    /// Formats a byte count: `.file` (the default) uses Finder's decimal units, `.memory`
    /// binary units as Activity Monitor does. Negative input is treated as zero.
    public static func bytes(
        _ count: Int64, style: ByteCountFormatStyle.Style = .file, locale: Locale = .autoupdatingCurrent
    ) -> String {
        let format = ByteCountFormatStyle(
            style: style, allowedUnits: .all, spellsOutZero: false, includesActualByteCount: false,
            locale: locale)
        return format.format(max(count, 0))
    }
}
