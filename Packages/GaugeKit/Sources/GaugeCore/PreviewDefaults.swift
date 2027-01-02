import Foundation

/// Settings that live in memory only, for Xcode's previews. Nothing goes to macOS's settings service or the disk.
///
/// The tests have a class of their own, `TestDefaults`, which answers as a real store does in more ways: were it here,
/// the app's tests would bring a second copy of this module.
package final class PreviewDefaults: UserDefaults, @unchecked Sendable {
    /// Guards the values: `UserDefaults` can be used from any thread.
    private let lock = NSLock()
    private var saved: [String: Any] = [:]
    private var registered: [String: Any] = [:]

    /// New settings with nothing in them.
    package static func empty() -> UserDefaults {
        // Nil is the process's own domain, which is open anyway. Everything below keeps away from it. macOS refuses
        // only some names, so there is always one.
        PreviewDefaults(suiteName: nil) ?? .standard
    }

    // The typed getters come through this.
    override package func object(forKey key: String) -> Any? { lock.withLock { saved[key] ?? registered[key] } }

    override package func set(_ value: Any?, forKey key: String) { lock.withLock { saved[key] = value } }
    override package func removeObject(forKey key: String) { lock.withLock { saved[key] = nil } }
    override package func register(defaults: [String: Any]) { lock.withLock { registered.merge(defaults) { $1 } } }

    // The typed setters of the real one may not come through `set(_: Any?)`.
    override package func set(_ value: Bool, forKey key: String) { set(value as NSNumber, forKey: key) }
    override package func set(_ value: Int, forKey key: String) { set(value as NSNumber, forKey: key) }
    override package func set(_ value: Float, forKey key: String) { set(value as NSNumber, forKey: key) }
    override package func set(_ value: Double, forKey key: String) { set(value as NSNumber, forKey: key) }
    /// Gauge saves no URLs, but a plain `nil` ends up here.
    override package func set(_ url: URL?, forKey key: String) { set(url?.absoluteString as Any?, forKey: key) }
}
