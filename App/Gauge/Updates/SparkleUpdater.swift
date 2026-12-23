import Foundation
import GaugeCore
import Sparkle

/// Gauge's updater: Sparkle's standard controller, its delegates, and the only file that
/// imports Sparkle.
///
/// The controller is created stopped. `start()` starts it only in a configured build
/// (`UpdateConfiguration.isConfigured`), so a debug or placeholder build makes no requests.
/// Consent is Sparkle's own: it asks once, on the second launch, because Info.plist doesn't set
/// `SUEnableAutomaticChecks`.
@MainActor
final class SparkleUpdater: NSObject, UpdaterControlling, SPUUpdaterDelegate, SPUStandardUserDriverDelegate {
    private static let logger = Log.logger(category: "updates")

    /// Lazy because it takes `self` as both delegates; first touched in `init`.
    private lazy var controller = SPUStandardUpdaterController(
        startingUpdater: false, updaterDelegate: self, userDriverDelegate: self)
    private var canCheckObservation: NSKeyValueObservation?

    var onStateChange: (@MainActor () -> Void)?

    override init() {
        super.init()
        // SPUUpdater is main-thread only (NS_SWIFT_UI_ACTOR), so KVO fires on the main thread.
        canCheckObservation = controller.updater.observe(\.canCheckForUpdates) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.onStateChange?() }
        }
    }

    /// Starts Sparkle's scheduler, which checks only once the user has agreed. Does
    /// nothing in a debug build, or one whose feed or public key is still a placeholder.
    func start() {
        guard UpdateConfiguration.isConfigured else {
            Self.logger.info("Updates not configured in this build; the updater stays off")
            return
        }
        controller.startUpdater()
        onStateChange?()
    }

    var automaticallyChecksForUpdates: Bool {
        get { controller.updater.automaticallyChecksForUpdates }
        set {
            controller.updater.automaticallyChecksForUpdates = newValue
            onStateChange?()
        }
    }

    var canCheckForUpdates: Bool { controller.updater.canCheckForUpdates }

    var lastUpdateCheckDate: Date? { controller.updater.lastUpdateCheckDate }

    func checkForUpdates() {
        guard canCheckForUpdates else { return }
        controller.checkForUpdates(nil)
    }

    // MARK: SPUUpdaterDelegate

    func feedURLString(for updater: SPUUpdater) -> String? {
        UpdateConfiguration.feedURLString
    }

    func updater(
        _ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?
    ) {
        // Sparkle has already shown any alert the user needs; only log and refresh here.
        if let error {
            Self.logger.error("Update cycle ended with an error: \(error.localizedDescription, privacy: .public)")
        }
        onStateChange?()
    }

    // MARK: SPUStandardUserDriverDelegate

    /// Gauge is a menu bar app (`LSUIElement`), so Sparkle should remind it gently rather
    /// than bring a window forward unprompted.
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }
}
