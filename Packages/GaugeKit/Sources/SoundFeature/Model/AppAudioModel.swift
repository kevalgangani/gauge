import AppKit
import CoreAudio
import Foundation
import GaugeCore
import Observation
import SystemKit

/// The mixer: the apps using audio, each one's volume, mute and output, and keeping their
/// audio routed to match. Only apps the user changed are routed; the rest play untouched.
///
/// The list follows Core Audio as it changes (processes coming and going, starting and stopping),
/// with bursts of changes merged into one refresh. Routing, and its recovery from format
/// changes, sleep and stuck routes, is in `AppAudioModel+Routing.swift`.
@MainActor
@Observable
final class AppAudioModel {
    /// One app as the mixer lists it.
    struct App: Identifiable, Equatable {
        let id: String
        let name: String
        let bundleURL: URL?
        /// Whether it is playing now.
        let isPlaying: Bool
        /// Whether it is running (it has audio processes).
        let isRunning: Bool
        let setting: AppAudioSetting
        let isPinned: Bool
        /// How the mixer treats it.
        var kind: AppAudioKind = .normal
        /// For a call app, whether the user allowed volume control.
        var allowsControl = false

        /// Whether Gauge never touches it (a pro-audio host, Zoom).
        var managesOwnAudio: Bool { kind == .ownAudio }
        /// Whether its volume and output can be changed here.
        var isControllable: Bool { kind == .normal || (kind == .callApp && allowsControl) }
    }

    /// An app's processes, grouped under the app they play for.
    typealias Group = (identity: AppIdentity, processes: [AudioProcess])

    static let logger = Log.logger(category: "sound")
    private static let settingsKey = "sound.apps.settings"
    private static let pinnedKey = "sound.apps.pinned"
    private static let callAppsKey = "sound.apps.callAppsAllowed"
    private static let hiddenKey = "sound.apps.hidden"
    private static let arrangementKey = "sound.apps.order"
    private static let hidesInactiveKey = "sound.apps.hideInactive"
    /// The shortest time between two refreshes. An app's own volume applies from the refresh after
    /// it starts to play, so this is the longest delay that still feels like none, 0.1 s (Miller,
    /// 1968). Reading the 28 processes using audio on a MacBook took 7 ms, so even changes that
    /// never stop cost under a tenth of one core.
    static let refreshGap: TimeInterval = 0.1

    /// The apps to show, pinned first, in the user's order: every app with audio, or with
    /// ``hidesInactiveApps`` only those playing, pinned or changed. Hidden apps aren't listed.
    private(set) var apps: [App] = []
    /// Apps hidden from the list, name by id; they play untouched until shown again.
    private(set) var hiddenApps: [String: String]
    /// Whether apps that aren't playing are left out of the list (unless pinned or changed).
    var hidesInactiveApps: Bool {
        didSet {
            defaults.set(hidesInactiveApps, forKey: Self.hidesInactiveKey)
            refresh()
        }
    }
    /// Apps whose audio couldn't be routed, by name; shown with a hint about the permission.
    var failedApps: [String] = []

    /// Whether per-app audio works on this Mac.
    var isSupported: Bool { system.isSupported }

    @ObservationIgnored let system: any AppAudioSystem
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let outputs: @MainActor () -> AppAudioOutputs
    @ObservationIgnored private var settings: [String: AppAudioSetting]
    @ObservationIgnored private var pinned: [String]
    @ObservationIgnored private var callAppsAllowed: Set<String>
    @ObservationIgnored private var arrangement: [String]
    @ObservationIgnored var routes: [String: RouteRecord] = [:]
    @ObservationIgnored var failed: Set<String> = []
    @ObservationIgnored var recovery = RouteRecovery()
    /// The outputs at the last refresh.
    @ObservationIgnored var lastOutputs: AppAudioOutputs?
    @ObservationIgnored var watchTimer: Timer?
    /// Running apps whose setting needs a route but that have none while they are quiet; each is
    /// routed again as soon as it plays.
    @ObservationIgnored var resting: Set<String> = []
    /// The time now; tests set their own.
    @ObservationIgnored var now: () -> Date = { .now }
    @ObservationIgnored private var isListening = false
    @ObservationIgnored private var isDetailOpen = false
    /// Whether it only lists the apps, for a look in Settings, until somebody changes one.
    @ObservationIgnored private var isReadOnly = false
    @ObservationIgnored private var lastRefresh = Date.distantPast
    @ObservationIgnored private var refreshPending = false
    @ObservationIgnored private var wakeObserver: (any NSObjectProtocol)?

    init(
        system: any AppAudioSystem, defaults: UserDefaults = .standard,
        outputs: @escaping @MainActor () -> AppAudioOutputs
    ) {
        self.system = system
        self.defaults = defaults
        self.outputs = outputs
        settings = StoredJSON.dictionary(AppAudioSetting.self, forKey: Self.settingsKey, in: defaults)
        pinned = defaults.stringArray(forKey: Self.pinnedKey) ?? []
        callAppsAllowed = Set(defaults.stringArray(forKey: Self.callAppsKey) ?? [])
        hiddenApps = defaults.dictionary(forKey: Self.hiddenKey) as? [String: String] ?? [:]
        arrangement = defaults.stringArray(forKey: Self.arrangementKey) ?? []
        hidesInactiveApps = defaults.flag(forKey: Self.hidesInactiveKey, default: false)
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.didWake() } }
    }

    /// Starts applying saved settings when any app has one, so app volumes hold from launch
    /// whether or not a Sound item is shown.
    func startIfNeeded() {
        if settings.values.contains(where: AppAudioRules.needsRoute) { refresh() }
    }

    /// Whether only the list is wanted, for a look in Settings. What is already routed since launch
    /// stays so: letting go of it would be a change too.
    func setReadOnly(_ readOnly: Bool) {
        isReadOnly = readOnly && !isListening
    }

    /// The dropdown opened or closed: the list is kept current while it shows.
    func setDetailOpen(_ open: Bool) {
        isDetailOpen = open
        refresh()
    }

    /// Refreshes now, or once the shortest gap has passed if one just ran, so a single change
    /// shows at once and a burst costs one refresh.
    func requestRefresh() {
        guard !refreshPending else { return }
        let wait = Self.refreshGap - Date.now.timeIntervalSince(lastRefresh)
        guard wait > 0 else {
            refresh()
            return
        }
        refreshPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
            MainActor.assumeIsolated {
                self?.refreshPending = false
                self?.refresh()
            }
        }
    }

    /// Reads the processes again, updates the list and the routes.
    func refresh() {
        guard system.isSupported else { return }
        lastRefresh = .now
        var groups: [String: Group] = [:]
        for process in system.processes() {
            let identity = system.identity(of: process) ?? Self.otherAudio
            groups[identity.id, default: (identity, [])].processes.append(process)
        }
        let listed = groups.values.compactMap(app)
        let untouchable = Set(
            groups.keys.filter { id in
                let name = groups[id]?.identity.name ?? id
                return hiddenApps[id] != nil
                    || !Self.isControllable(AppAudioRules.kind(id: id, name: name), allowed: isCallAppAllowed(id))
            })
        if !isReadOnly {
            let outputs = outputs()
            retryFailed(ifChanged: outputs)
            updateRoutes(groups, devices: outputs, skipping: untouchable)
        }
        apps = AppAudioRules.ordered(
            listed, id: \.id, name: \.name, pinned: Set(pinned), arrangement: arrangement)
        updateListening()
    }

    /// Sound no app owns, filed under one row.
    private static var otherAudio: AppIdentity {
        AppIdentity(
            id: AppAudioRules.otherAudioID, name: String(localized: "Other Audio", bundle: .module), bundleURL: nil)
    }

    /// The row for `group`, or nil if it isn't shown.
    private func app(_ group: Group) -> App? {
        let id = group.identity.id
        let isPlaying = group.processes.contains(where: \.isPlaying)
        let isKept = isPlaying || pinned.contains(id) || AppAudioRules.needsRoute(setting(id))
        guard hiddenApps[id] == nil else { return nil }
        // Other Audio is many processes that come and go: shown only while it matters.
        guard isKept || (!hidesInactiveApps && id != AppAudioRules.otherAudioID) else { return nil }
        return App(
            id: id, name: group.identity.name, bundleURL: group.identity.bundleURL, isPlaying: isPlaying,
            isRunning: true, setting: setting(id), isPinned: pinned.contains(id),
            kind: AppAudioRules.kind(id: id, name: group.identity.name), allowsControl: isCallAppAllowed(id))
    }

    private func isCallAppAllowed(_ id: String) -> Bool { callAppsAllowed.contains(id.lowercased()) }

    private static func isControllable(_ kind: AppAudioKind, allowed: Bool) -> Bool {
        kind == .normal || (kind == .callApp && allowed)
    }

    // MARK: - Changes

    /// Sets `app`'s volume, 0...2 on the slider. A typed volume that brings the app back to
    /// normal also hands its audio straight back, as Reset does; a drag through 100% keeps
    /// the route, which would drop out if released mid-sound.
    func setVolume(_ volume: Double, app id: String, typed: Bool = false) {
        change(id) { $0.volume = min(max(volume, 0), AppAudioRules.maximumVolume) }
        if typed, setting(id) == .standard { routes.removeValue(forKey: id)?.route.stop() }
    }

    /// Mutes or unmutes `app`.
    func toggleMute(app id: String) {
        change(id) { $0.isMuted.toggle() }
    }

    /// Plays `app` through the output `uid`, or the default output for nil.
    func setOutput(_ uid: String?, app id: String) {
        change(id) { $0.outputUID = uid }
    }

    /// Puts `app` back to 100%, unmuted, on the default output, and hands its audio straight
    /// back to macOS.
    func reset(app id: String) {
        routes.removeValue(forKey: id)?.route.stop()
        change(id) { $0 = .standard }
    }

    /// Pins or unpins `app`; pinned apps stay listed, at the top.
    func togglePin(app id: String) {
        if let index = pinned.firstIndex(of: id) { pinned.remove(at: index) } else { pinned.append(id) }
        defaults.set(pinned, forKey: Self.pinnedKey)
        refresh()
    }

    /// Allows or stops volume control for call app `id`. Stopping hands its audio straight back;
    /// its saved volume and output are kept for when it is allowed again.
    func toggleCallAppControl(app id: String) {
        let key = id.lowercased()
        if callAppsAllowed.remove(key) == nil {
            callAppsAllowed.insert(key)
        } else {
            routes.removeValue(forKey: id)?.route.stop()
        }
        defaults.set(callAppsAllowed.sorted(), forKey: Self.callAppsKey)
        refresh()
    }

    /// Hides `app` from the list; it plays untouched, its settings kept, until shown again.
    func hide(app id: String) {
        hiddenApps[id] = apps.first { $0.id == id }?.name ?? id
        defaults.set(hiddenApps, forKey: Self.hiddenKey)
        routes.removeValue(forKey: id)?.route.stop()
        refresh()
    }

    /// Lists `app` again, with its saved settings.
    func show(app id: String) {
        isReadOnly = false
        hiddenApps[id] = nil
        defaults.set(hiddenApps, forKey: Self.hiddenKey)
        refresh()
    }

    /// Moves `app` to `index` among the listed apps of its group (pinned or not).
    func move(app id: String, to index: Int) {
        let isPinned = pinned.contains(id)
        let group = apps.filter { $0.isPinned == isPinned }.map(\.id)
        guard group.contains(id) else { return }
        arrangement = AppAudioRules.arrangement(arrangement, moving: id, to: index, among: group)
        defaults.set(arrangement, forKey: Self.arrangementKey)
        refresh()
    }

    /// Stops every route, for when Gauge quits; the apps play as before.
    func stopAll() {
        for record in routes.values { record.route.stop() }
        routes = [:]
        stopWatching()
        system.stopListening()
        isListening = false
    }

    func setting(_ id: String) -> AppAudioSetting { settings[id] ?? .standard }

    private func change(_ id: String, _ update: (inout AppAudioSetting) -> Void) {
        isReadOnly = false
        var setting = setting(id)
        update(&setting)
        settings[id] = setting == .standard ? nil : setting
        failed.remove(id)
        if let data = try? JSONEncoder().encode(settings) { defaults.set(data, forKey: Self.settingsKey) }
        refresh()
    }

    // MARK: - Listening

    /// Follows Core Audio while the dropdown shows, any app is routed, or any listed app has a
    /// saved setting that needs a route: it may be quiet, or not running yet.
    private func updateListening() {
        let isWaiting =
            !isReadOnly && settings.contains { hiddenApps[$0.key] == nil && AppAudioRules.needsRoute($0.value) }
        let active = isDetailOpen || !routes.isEmpty || isWaiting
        if active, !isListening {
            isListening = true
            system.listen { [weak self] in self?.requestRefresh() }
        } else if !active, isListening {
            system.stopListening()
            isListening = false
        }
        updateWatching()
    }

    /// After sleep: routes get a fresh chance, failed ones too, the list is read again, and once
    /// more a moment later, when devices have come back.
    func didWake() {
        recovery = RouteRecovery()
        failed = []
        for key in routes.keys { routes[key]?.lastFrames = nil }
        refresh()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            MainActor.assumeIsolated {
                self?.failed = []
                self?.refresh()
            }
        }
    }
}

/// The outputs as the mixer needs them: which are connected, which is the default, and how
/// each listed device connects.
struct AppAudioOutputs: Equatable {
    /// The connected outputs' uids.
    var connected: Set<String> = []
    /// The default output's uid.
    var defaultUID: String?
    /// The default output's id.
    var defaultID: AudioObjectID?
    /// Every listed device's transport, by id.
    var transports: [AudioObjectID: AudioTransport] = [:]
}
