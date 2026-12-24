import Foundation

extension LocalizedStringResource {
    /// The table ``verbatim(_:)`` names. No catalog has it, so nothing is ever looked up in it.
    public static let verbatimTable = "Verbatim"  // not a text: a table no catalog has.

    /// `text` as a resource that reads exactly as written in every language, for names the
    /// user or the system gave (a volume, a Bluetooth device), never translated.
    ///
    /// The key is the format `%@` with `text` as its argument, in ``verbatimTable``: the
    /// lookup misses, the format's default is used, and `text`, percent signs included, is
    /// passed through unchanged. String Catalogs don't extract it, as it isn't a literal.
    public static func verbatim(_ text: String) -> LocalizedStringResource {
        LocalizedStringResource("\(text)", table: verbatimTable)  // not a text: only the given text.
    }
}
