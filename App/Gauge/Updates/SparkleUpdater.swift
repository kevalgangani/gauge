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
    private(set) var state = UpdateState.unknown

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

    private func follow(_ event: UpdateState.Event) {
        state.follow(event)
        onStateChange?()
    }

    /// How a check ended that Sparkle ended with `error`. Finding nothing is an error to it, and so
    /// is a user who calls it off.
    nonisolated static func end(of error: (any Error)?) -> UpdateState.End {
        guard let error = error as NSError? else { return .done }
        guard error.domain == SUSparkleErrorDomain, let code = SUError(rawValue: OSStatus(error.code)) else {
            return .failed(reason: error.localizedDescription)
        }
        return switch code {
        case .noUpdateError: .done
        case .installationCanceledError, .installationAuthorizeLaterError: .cancelled
        default: .failed(reason: error.localizedDescription)
        }
    }

    /// What it means that Sparkle found nothing. Its "error" says why, and calls the user up to date
    /// even when it doesn't know.
    nonisolated static func nothingFound(_ error: any Error) -> UpdateState {
        let info = (error as NSError).userInfo
        let reason = (info[SPUNoUpdateFoundReasonKey] as? NSNumber)
            .flatMap { SPUNoUpdateFoundReason(rawValue: $0.int32Value) }
        return switch reason {
        case .onLatestVersion, .onNewerThanLatestVersion: .upToDate
        case .systemIsTooOld, .systemIsTooNew, .hardwareDoesNotSupportARM64:
            .noUpdate(reason: info[NSLocalizedRecoverySuggestionErrorKey] as? String ?? error.localizedDescription)
        default: .noUpdate(reason: nil)
        }
    }

    // MARK: SPUUpdaterDelegate

    func feedURLString(for updater: SPUUpdater) -> String? {
        UpdateConfiguration.feedURLString
    }

    func updater(_ updater: SPUUpdater, mayPerform updateCheck: SPUUpdateCheck) throws {
        follow(.checkStarted)
    }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        follow(.found(version: item.displayVersionString))
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: any Error) {
        follow(.foundNothing(Self.nothingFound(error)))
    }

    func updater(_ updater: SPUUpdater, willDownloadUpdate item: SUAppcastItem, with request: NSMutableURLRequest) {
        follow(.downloadStarted(version: item.displayVersionString))
    }

    func updater(_ updater: SPUUpdater, didDownloadUpdate item: SUAppcastItem) {
        follow(.downloaded(version: item.displayVersionString))
    }

    func userDidCancelDownload(_ updater: SPUUpdater) {
        follow(.downloadCancelled)
    }

    func updater(
        _ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: (any Error)?
    ) {
        // Sparkle has already shown any alert the user needs; only log and refresh here.
        if let error {
            Self.logger.error("Update cycle ended with an error: \(error.localizedDescription, privacy: .public)")
        }
        follow(.ended(Self.end(of: error)))
    }

    // MARK: SPUStandardUserDriverDelegate

    /// Gauge is a menu bar app (`LSUIElement`), so Sparkle should remind it gently rather
    /// than bring a window forward unprompted.
    nonisolated var supportsGentleScheduledUpdateReminders: Bool { true }
}
