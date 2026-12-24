import Foundation
import Observation

/// The state behind the "Updates" group of the About page.
///
/// It mirrors the updater into stored properties, refreshed whenever the updater reports
/// a change, so SwiftUI observes them. In a build that isn't configured for updates
/// (`UpdateConfiguration.isConfigured`), both controls are disabled and the title says why.
@MainActor
@Observable
final class UpdatesModel {
    /// Whether this build may check for updates at all.
    let isConfigured: Bool

    /// The automatic-check switch. Changing it records the user's consent with Sparkle,
    /// but only in a configured build.
    var automaticallyChecks: Bool {
        didSet {
            guard isConfigured, automaticallyChecks != updater.automaticallyChecksForUpdates else { return }
            updater.automaticallyChecksForUpdates = automaticallyChecks
        }
    }

    /// Whether "Check Now" is enabled: the build is configured and no check is running.
    private(set) var canCheckNow: Bool

    /// How far a check and the update after it are.
    private(set) var state: UpdateState = .unknown
    private var lastCheck: Date?

    @ObservationIgnored private let updater: any UpdaterControlling
    @ObservationIgnored private let appVersion: String
    @ObservationIgnored private let now: @MainActor () -> Date

    init(
        updater: any UpdaterControlling, isConfigured: Bool, appVersion: String,
        now: @escaping @MainActor () -> Date = Date.init
    ) {
        self.updater = updater
        self.isConfigured = isConfigured
        self.appVersion = appVersion
        self.now = now
        self.automaticallyChecks = updater.automaticallyChecksForUpdates
        self.canCheckNow = false
        updater.onStateChange = { [weak self] in self?.refresh() }
        refresh()
    }

    /// Starts a manual check, which the spec allows before consent. Ignored while one is
    /// running or in a build that isn't configured.
    func checkNow() {
        guard canCheckNow else { return }
        updater.checkForUpdates()
    }

    /// Re-reads the updater's state.
    func refresh() {
        let checks = updater.automaticallyChecksForUpdates
        if automaticallyChecks != checks {
            automaticallyChecks = checks
        }
        canCheckNow = isConfigured && updater.canCheckForUpdates
        state = updater.state
        lastCheck = updater.lastUpdateCheckDate
    }

    /// The state in a few words, or why updates are off.
    var title: String {
        guard isConfigured else { return String(localized: "Updates aren't set up in this build.") }
        return switch state {
        case .unknown: String(localized: "Gauge \(appVersion)")
        case .checking: String(localized: "Checking for updates")
        case .upToDate: String(localized: "Gauge is up to date")
        case .noUpdate(.some): String(localized: "The new version isn't for this Mac")
        case .noUpdate(nil): String(localized: "No update found")
        case .available(let version): String(localized: "Gauge \(version) is available")
        case .downloading(let version): String(localized: "Downloading Gauge \(version)")
        case .readyToInstall(let version): String(localized: "Gauge \(version) is ready to install")
        case .checkFailed: String(localized: "Couldn't check for updates")
        case .updateFailed: String(localized: "Couldn't update Gauge")
        }
    }

    /// What went wrong, or why there is nothing for this Mac, else when updates were last checked for;
    /// nil in a build without updates.
    var detail: String? {
        guard isConfigured else { return nil }
        return switch state {
        case .checkFailed(let reason), .updateFailed(let reason), .noUpdate(.some(let reason)): reason
        case .unknown, .noUpdate(nil), .checking, .upToDate, .available, .downloading, .readyToInstall:
            UpdateStatusFormatter.lastChecked(lastCheck, now: now(), calendar: .current, locale: .current)
        }
    }

    /// Whether Sparkle has an update to show: "Check Now" then brings its window forward.
    var hasUpdate: Bool { state.version != nil }
}
