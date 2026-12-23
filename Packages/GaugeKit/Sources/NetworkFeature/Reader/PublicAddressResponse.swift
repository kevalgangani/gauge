import Foundation

/// The checks the service's answer goes through, since it is untrusted input: how large it
/// may be, and what a name, a country code and a network number may look like.
enum PublicAddressResponse {
    /// The largest body accepted; a real answer is under 1 KB.
    static let maxBodyBytes = 16_384
    /// The longest text kept for a name; longer text is cut.
    static let maxTextLength = 100
    /// The most digits an autonomous system number has (32 bits).
    private static let maxASNDigits = 10

    /// `text` trimmed, without control characters and cut to ``maxTextLength``; `nil` if empty.
    static func capped(_ text: String?) -> String? {
        guard let text else { return nil }
        let scalars = text.unicodeScalars.filter { $0.properties.generalCategory != .control }
        let printable = String(String.UnicodeScalarView(scalars))
        let trimmed = printable.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : String(trimmed.prefix(maxTextLength))
    }

    /// Two ASCII letters in upper case, or `nil`.
    static func countryCode(_ text: String?) -> String? {
        guard let text, text.count == 2, text.allSatisfy({ $0.isASCII && $0.isLetter }) else { return nil }
        return text.uppercased()
    }

    /// Up to ten ASCII digits, or `nil`.
    static func asn(_ text: String?) -> String? {
        guard let text, (1...maxASNDigits).contains(text.count), text.allSatisfy({ $0.isASCII && $0.isNumber })
        else { return nil }
        return text
    }
}
