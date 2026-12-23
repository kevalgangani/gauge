import Foundation

/// Where Gauge looks for updates, and whether this build is set up to look at all.
///
/// A debug build, or one with the placeholder feed or the placeholder public key, never starts
/// Sparkle, so it makes no network requests and shows no "updater failed to start" alert.
enum UpdateConfiguration {
    /// The appcast of the newest non-prerelease on GitHub Releases.
    ///
    /// Hosted at github.com/kevalgangani/gauge (see docs/RELEASING.md).
    static let feedURLString = "https://github.com/kevalgangani/gauge/releases/latest/download/appcast.xml"

    /// The account name left in `feedURLString` until the repository is public.
    static let placeholderOwner = "OWNER"

    /// The Info.plist key holding Sparkle's EdDSA (Ed25519) public key, base64-encoded.
    static let publicKeyInfoKey = "SUPublicEDKey"

    /// Length in bytes of an Ed25519 public key.
    private static let publicKeyLength = 32

    /// The only scheme the feed may use.
    private static let requiredScheme = "https"

    /// Whether a build with this feed and public key may check for updates: the feed is an
    /// HTTPS URL without the placeholder account, and the key decodes to 32 bytes.
    static func isConfigured(feedURLString: String, publicEDKey: String?) -> Bool {
        guard let url = URL(string: feedURLString), url.scheme == requiredScheme else {
            return false
        }
        guard !feedURLString.contains("/\(placeholderOwner)/") else {
            return false
        }
        guard let publicEDKey, let key = Data(base64Encoded: publicEDKey) else {
            return false
        }
        return key.count == publicKeyLength
    }

    /// Whether this build may check for updates, reading the key from the app's Info.plist.
    ///
    /// Never in a debug build: an update would replace it with a release build, which uses the
    /// real app's bundle identifier, and so its settings and history.
    static var isConfigured: Bool {
        #if DEBUG
            false
        #else
            isConfigured(
                feedURLString: feedURLString,
                publicEDKey: Bundle.main.object(forInfoDictionaryKey: publicKeyInfoKey) as? String)
        #endif
    }
}
