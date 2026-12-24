import Foundation

extension LocalizedStringResource {
    /// The table ``verbatim(_:)`` names. No catalog has it, so nothing is ever looked up in it.
    public static let verbatimTable = "Verbatim"  // not a text: a table no catalog has.

    /// No words at all, for a line that is left out. A `""` literal would be sent to translators.
    public static let blank = verbatim("")

    /// `text` as a resource that reads exactly as written in every language, for names the
    /// user or the system gave (a volume, a Bluetooth device), never translated.
    ///
    /// The key is the format `%@` with `text` as its argument, in ``verbatimTable``: the
    /// lookup misses, the format's default is used, and `text`, percent signs included, is
    /// passed through unchanged. The key is put together by hand: from a literal, the compiler would
    /// send "%@" to translators.
    public static func verbatim(_ text: String) -> LocalizedStringResource {
        var key = String.LocalizationValue.StringInterpolation(literalCapacity: 0, interpolationCount: 1)
        key.appendInterpolation(text)
        return LocalizedStringResource(String.LocalizationValue(stringInterpolation: key), table: verbatimTable)
    }
}
