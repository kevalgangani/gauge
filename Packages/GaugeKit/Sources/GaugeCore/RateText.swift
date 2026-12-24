import Foundation

/// The units of a rate, all written here, so a language writes each one way wherever Gauge shows it.
public enum RateText {
    /// `amount`, an amount of bytes such as "12 kB", for each second.
    public static func perSecond(_ amount: String, locale: Locale = .autoupdatingCurrent) -> String {
        String(localized: "\(amount)/s", bundle: .module, locale: locale)
    }

    /// The symbol of a byte rate in `unit` without a number, such as "MB/s", or "Mo/s" in French.
    public static func byteSymbol(_ unit: UnitInformationStorage, locale: Locale = .autoupdatingCurrent) -> String {
        // As Foundation writes it beside a number, so the list reads as the values do.
        let written = Measurement(value: 2, unit: unit).formatted(
            .measurement(width: .abbreviated, usage: .asProvided).locale(locale).attributed)
        let symbol = written.runs.filter { $0.measurement == .unit }.map { String(written[$0.range].characters) }
        return perSecond(symbol.joined(), locale: locale)
    }
}

/// A rate in bits, as internet plans and Wi-Fi links are sold; Foundation has no such units.
public enum BitRateUnit: Sendable {
    case kilobits, megabits, gigabits

    /// `number`, already written, with the unit.
    public func text(_ number: String, locale: Locale = .autoupdatingCurrent) -> String {
        switch self {
        case .kilobits: String(localized: "\(number) kbps", bundle: .module, locale: locale)
        case .megabits: String(localized: "\(number) Mbps", bundle: .module, locale: locale)
        case .gigabits: String(localized: "\(number) Gbps", bundle: .module, locale: locale)
        }
    }

    /// The unit without a number: what is left of its text, so there is nothing else to translate.
    public func symbol(locale: Locale = .autoupdatingCurrent) -> String {
        text("", locale: locale).trimmingCharacters(in: .whitespaces)
    }
}
