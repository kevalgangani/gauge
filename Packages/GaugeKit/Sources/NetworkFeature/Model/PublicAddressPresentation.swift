import Foundation

/// Where one family's lookup stands.
enum PublicLookup: Equatable, Sendable {
    /// Not asked yet, or forgotten after a network change.
    case idle
    /// A request is in flight.
    case loading
    /// The service answered.
    case loaded(PublicAddressInfo)
    /// The request failed; the row shows "—".
    case failed

    var info: PublicAddressInfo? {
        if case .loaded(let info) = self { return info }
        return nil
    }

    var isFinished: Bool {
        switch self {
        case .loaded, .failed: true
        case .idle, .loading: false
        }
    }
}

/// What the Public Address tile shows. Pure, so it is tested without views.
///
/// Location and provider come from the IPv4 answer, falling back to IPv6. The city is left
/// out: the two families can place the same Mac in different cities. Each row shows a
/// spinner while its lookup runs, never a stale value or "—".
struct PublicAddressSection: Equatable {
    /// Whether the location and provider rows wait for their source: the IPv4 lookup, or
    /// the IPv6 one when IPv4 failed.
    let detailsLoading: Bool
    /// The IPv4 address, or `nil` for "—".
    let ipv4: String?
    /// The IPv6 address, or `nil` for "—".
    let ipv6: String?
    /// Flag, country and region, for example "🇮🇳 India · Maharashtra".
    let location: String?
    /// The network's operator and AS number, for example "Reliance Jio Infocomm Limited (AS55836)".
    let provider: String?

    /// The families still looking up; their rows show a spinner instead of a value.
    private let loading: Set<IPFamily>

    /// Whether any row is still loading.
    var isLoading: Bool { !loading.isEmpty || detailsLoading }

    /// Whether the row for `family` shows a spinner.
    func isLoading(_ family: IPFamily) -> Bool { loading.contains(family) }

    private static let regionalIndicatorA: UInt32 = 0x1F1E6

    init(ipv4: PublicLookup, ipv6: PublicLookup, locale: Locale = .autoupdatingCurrent) {
        loading = Set(IPFamily.allCases.filter { !($0 == .ipv4 ? ipv4 : ipv6).isFinished })
        detailsLoading = !ipv4.isFinished || (ipv4 == .failed && !ipv6.isFinished)
        self.ipv4 = ipv4.info?.address
        self.ipv6 = ipv6.info?.address
        let details = ipv4.info ?? ipv6.info
        location = details.flatMap { Self.location($0, locale: locale) }
        provider = details.flatMap(Self.provider)
    }

    /// The address shown for `family`, or `nil` when the row shows "—".
    func address(for family: IPFamily) -> String? {
        family == .ipv4 ? ipv4 : ipv6
    }

    /// Whether "Copy Address" is offered: only for a real address, never for "—".
    static func canCopy(_ address: String?) -> Bool {
        address.map { !$0.isEmpty } ?? false
    }

    /// `address` for display, allowed to break onto a second line only after a colon
    /// (a zero-width space follows each). Copy the plain address, never this.
    static func wrappable(_ address: String) -> String {
        address.replacingOccurrences(of: ":", with: ":\u{200B}")
    }

    /// The flag emoji for a two-letter country code, or `nil` for anything else.
    static func flag(_ countryCode: String) -> String? {
        let letters = countryCode.uppercased().unicodeScalars
        // not a text: the letters a country code is made of.
        guard letters.count == 2, letters.allSatisfy({ ("A"..."Z").contains($0) }) else { return nil }
        let scalars = letters.compactMap { Unicode.Scalar(regionalIndicatorA + $0.value - 65) }
        return String(String.UnicodeScalarView(scalars))
    }

    /// The VoiceOver label for an address row, for example "Public IPv4 address, 203.0.113.7".
    static func accessibilityLabel(
        family: IPFamily, value: String?, locale: Locale = .autoupdatingCurrent
    ) -> String {
        let shown = value ?? String(localized: "unavailable", bundle: .module, locale: locale)
        switch family {
        case .ipv4: return String(localized: "Public IPv4 address, \(shown)", bundle: .module, locale: locale)
        case .ipv6: return String(localized: "Public IPv6 address, \(shown)", bundle: .module, locale: locale)
        }
    }

    /// The country in Gauge's language, where the system knows its code; the service writes English.
    private static func location(_ info: PublicAddressInfo, locale: Locale) -> String? {
        let named = info.countryCode.flatMap { locale.localizedString(forRegionCode: $0) }
        let place: String?
        switch (named ?? info.countryName, info.regionName) {
        case (let country?, let region?): place = String(localized: "\(country) · \(region)", bundle: .module)
        case (let country?, nil): place = country
        case (nil, let region?): place = region
        case (nil, nil): place = nil
        }
        guard let place else { return nil }
        guard let flag = info.countryCode.flatMap(flag) else { return place }
        return "\(flag) \(place)"
    }

    private static func provider(_ info: PublicAddressInfo) -> String? {
        switch (info.organization, info.asn) {
        case (let name?, let asn?): String(localized: "\(name) (AS\(asn))", bundle: .module)
        case (let name?, nil): name
        case (nil, let asn?): "AS\(asn)"
        case (nil, nil): nil
        }
    }
}
