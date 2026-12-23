import Foundation
import Testing

@testable import Gauge

/// Pins when a build counts as configured for updates, so a placeholder build never
/// starts Sparkle.
struct UpdateConfigurationTests {
    /// Base64 of 32 zero bytes: the shape of a real Ed25519 public key.
    private let validKey = Data(count: 32).base64EncodedString()
    /// Base64 of 31 bytes: one short of a key.
    private let base64Of31Bytes = Data(count: 31).base64EncodedString()
    private let placeholderFeed = "https://github.com/OWNER/gauge/releases/latest/download/appcast.xml"
    private let realFeed = "https://github.com/octo/gauge/releases/latest/download/appcast.xml"

    @Test func placeholderOwnerIsNotConfigured() {
        #expect(!UpdateConfiguration.isConfigured(feedURLString: placeholderFeed, publicEDKey: validKey))
    }

    @Test func placeholderKeyIsNotConfigured() {
        #expect(
            !UpdateConfiguration.isConfigured(
                feedURLString: realFeed, publicEDKey: "REPLACE_WITH_SPARKLE_PUBLIC_ED_KEY"))
        #expect(!UpdateConfiguration.isConfigured(feedURLString: realFeed, publicEDKey: nil))
        #expect(!UpdateConfiguration.isConfigured(feedURLString: realFeed, publicEDKey: base64Of31Bytes))
    }

    @Test func realOwnerAndKeyIsConfigured() {
        #expect(UpdateConfiguration.isConfigured(feedURLString: realFeed, publicEDKey: validKey))
    }

    /// Tests run in a Debug build. An update would replace it with a release build, which uses the
    /// real app's bundle identifier, settings and history.
    @Test func aDebugBuildIsNeverConfigured() {
        #expect(!UpdateConfiguration.isConfigured)
    }

    @Test func feedIsHTTPSLatestAppcast() {
        #expect(UpdateConfiguration.feedURLString.hasPrefix("https://github.com/"))
        #expect(UpdateConfiguration.feedURLString.hasSuffix("/releases/latest/download/appcast.xml"))
    }

    @Test func nonHTTPSFeedIsNotConfigured() {
        #expect(
            !UpdateConfiguration.isConfigured(
                feedURLString: "http://github.com/octo/gauge/a.xml", publicEDKey: validKey))
    }
}
