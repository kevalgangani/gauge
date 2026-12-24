import Foundation
import Testing

@testable import NetworkFeature

@Suite struct PublicAddressPresentationTests {
    @Test func showsBothFamiliesWithTheIPv4Region() {
        let section = PublicAddressSection(ipv4: .loaded(.fixtureV4), ipv6: .loaded(.fixtureV6))
        #expect(!section.isLoading)
        #expect(section.ipv4 == "203.0.113.7")
        #expect(section.ipv6 == "2001:db8::1")
        #expect(section.location == "🇮🇳 India · Maharashtra")
        #expect(section.provider == "Reliance Jio Infocomm Limited (AS55836)")
    }

    @Test func missingIPv6LeavesOnlyItsRowEmpty() {
        let section = PublicAddressSection(ipv4: .loaded(.fixtureV4), ipv6: .failed)
        #expect(!section.isLoading)
        #expect(section.ipv4 == "203.0.113.7")
        #expect(section.ipv6 == nil)
        #expect(section.location == "🇮🇳 India · Maharashtra")
        #expect(section.provider == "Reliance Jio Infocomm Limited (AS55836)")
    }

    @Test func fallsBackToIPv6DetailsWhenIPv4Failed() {
        let section = PublicAddressSection(ipv4: .failed, ipv6: .loaded(.fixtureV6))
        #expect(section.ipv4 == nil)
        #expect(section.location == "🇮🇳 India · Gujarat")
    }

    @Test func bothFailedShowsNothing() {
        let section = PublicAddressSection(ipv4: .failed, ipv6: .failed)
        #expect(!section.isLoading)
        #expect(section.ipv4 == nil)
        #expect(section.ipv6 == nil)
        #expect(section.location == nil)
        #expect(section.provider == nil)
    }

    @Test(arguments: [
        (PublicLookup.loading, PublicLookup.loading), (.idle, .idle), (.loaded(.fixtureV4), .loading), (.failed, .idle),
    ])
    func isLoadingUntilBothFamiliesFinish(_ ipv4: PublicLookup, _ ipv6: PublicLookup) {
        #expect(PublicAddressSection(ipv4: ipv4, ipv6: ipv6).isLoading)
    }

    @Test func eachRowLoadsOnItsOwn() {
        let section = PublicAddressSection(ipv4: .loaded(.fixtureV4), ipv6: .loading)
        #expect(!section.isLoading(.ipv4))
        #expect(section.isLoading(.ipv6))
        #expect(section.ipv6 == nil)
        #expect(!section.detailsLoading)
        #expect(section.location == "🇮🇳 India · Maharashtra")
    }

    @Test func detailsLoadUntilTheirSourceFinishes() {
        #expect(PublicAddressSection(ipv4: .loading, ipv6: .loaded(.fixtureV6)).detailsLoading)
        #expect(PublicAddressSection(ipv4: .failed, ipv6: .loading).detailsLoading)
        #expect(!PublicAddressSection(ipv4: .failed, ipv6: .loaded(.fixtureV6)).detailsLoading)
        #expect(!PublicAddressSection(ipv4: .failed, ipv6: .failed).detailsLoading)
    }

    /// The service answers in English; the country's name is the system's, the region stays.
    @Test func theCountryIsNamedInTheGivenLanguage() {
        let german = Locale(identifier: "de")
        let section = PublicAddressSection(ipv4: .loaded(.fixtureV4), ipv6: .failed, locale: german)
        #expect(section.location == "🇮🇳 Indien · Maharashtra")
    }

    @Test func theServicesNameStandsWhereThereIsNoCode() {
        let info = PublicAddressInfo(
            family: .ipv4, address: "203.0.113.7", countryCode: nil, countryName: "Somewhere", regionName: nil,
            asn: nil, organization: nil)
        #expect(PublicAddressSection(ipv4: .loaded(info), ipv6: .failed).location == "Somewhere")
    }

    @Test func flagEmojiComesFromTheCountryCode() {
        #expect(PublicAddressSection.flag("IN") == "🇮🇳")
        #expect(PublicAddressSection.flag("us") == "🇺🇸")
        #expect(PublicAddressSection.flag("GBR") == nil)
        #expect(PublicAddressSection.flag("1A") == nil)
        #expect(PublicAddressSection.flag("") == nil)
    }

    @Test func locationAndProviderWithMissingParts() {
        let bare = PublicAddressInfo(
            family: .ipv4, address: "203.0.113.7", countryCode: nil, countryName: "India", regionName: nil,
            asn: "55836", organization: nil)
        let section = PublicAddressSection(ipv4: .loaded(bare), ipv6: .failed)
        #expect(section.location == "India")
        #expect(section.provider == "AS55836")
        let nothing = PublicAddressInfo(
            family: .ipv4, address: "203.0.113.7", countryCode: "IN", countryName: nil, regionName: "Maharashtra",
            asn: nil, organization: "Jio")
        let other = PublicAddressSection(ipv4: .loaded(nothing), ipv6: .failed)
        // The system names the country of a code the service sent without a name.
        #expect(other.location == "🇮🇳 India · Maharashtra")
        #expect(other.provider == "Jio")
    }

    @Test func accessibilityLabelsNameTheRow() {
        let en = Locale(identifier: "en_US")
        let ipv4 = PublicAddressSection.accessibilityLabel(family: .ipv4, value: "203.0.113.7", locale: en)
        let ipv6 = PublicAddressSection.accessibilityLabel(family: .ipv6, value: nil, locale: en)
        #expect(ipv4 == "Public IPv4 address, 203.0.113.7")
        #expect(ipv6 == "Public IPv6 address, unavailable")
    }

    @Test func copyIsOfferedOnlyForAnAddress() {
        let section = PublicAddressSection(ipv4: .loaded(.fixtureV4), ipv6: .failed)
        #expect(section.address(for: .ipv4) == "203.0.113.7")
        #expect(section.address(for: .ipv6) == nil)
        #expect(PublicAddressSection.canCopy(section.address(for: .ipv4)))
        #expect(!PublicAddressSection.canCopy(section.address(for: .ipv6)))
        #expect(!PublicAddressSection.canCopy(""))
    }

    @Test func ipv6AddressesMayBreakOnlyAfterAColon() {
        let zws = "\u{200B}"
        let shown = PublicAddressSection.wrappable("2001:db8::1")
        #expect(shown == "2001:\(zws)db8:\(zws):\(zws)1")
        #expect(shown.replacingOccurrences(of: zws, with: "") == "2001:db8::1")
        #expect(PublicAddressSection.wrappable("203.0.113.7") == "203.0.113.7")
    }
}

@Suite struct PublicAddressFootnoteTests {
    private let locale = Locale(identifier: "en_US")

    @Test func namesTheServiceBeforeTheFirstAnswer() {
        #expect(NetworkPublicAddress.sourceLine(updatedAt: nil, locale: locale) == "From geojs.io")
    }

    @Test func saysHowLongAgoItAnswered() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let line = NetworkPublicAddress.sourceLine(
            updatedAt: now.addingTimeInterval(-120), now: now, locale: locale)
        #expect(line.hasPrefix("From geojs.io · "))
        #expect(line.contains("2"))
    }
}
