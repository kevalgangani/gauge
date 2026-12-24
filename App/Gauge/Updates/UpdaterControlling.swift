import Foundation

/// What the Settings model needs from the updater. `SparkleUpdater` is the real one; tests
/// use a fake, so nothing outside `SparkleUpdater.swift` imports Sparkle.
@MainActor
protocol UpdaterControlling: AnyObject {
    /// Whether scheduled checks run. Writing it records the user's consent, so Sparkle
    /// never asks again.
    var automaticallyChecksForUpdates: Bool { get set }
    /// False while a check is running or the updater hasn't started.
    var canCheckForUpdates: Bool { get }
    /// When the last check finished, if there has been one.
    var lastUpdateCheckDate: Date? { get }
    /// How far a check and the update after it are.
    var state: UpdateState { get }
    /// Starts a user-initiated check, which Sparkle reports in its own window, or brings that window
    /// forward while there is one.
    func checkForUpdates()
    /// Called when any of the values above may have changed.
    var onStateChange: (@MainActor () -> Void)? { get set }
}
