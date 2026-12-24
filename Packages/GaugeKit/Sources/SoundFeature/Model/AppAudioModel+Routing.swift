import CoreAudio
import Foundation
import SystemKit

/// A route the mixer keeps, with what it was built for and how it was doing at the last check.
struct RouteRecord {
    let route: any AppAudioRoute
    /// The processes and output it was built for.
    let key: String
    /// Whether the app was playing at the last refresh.
    var isPlaying = false
    /// The frames it had played at the last check, nil before the first.
    var lastFrames: UInt64?
    /// When the app was last seen playing (or the route was built, if it wasn't).
    var lastPlayed: Date
}

/// What the mixer remembers about routes that went wrong, so it retries once, then gives up and
/// lets the app play untouched rather than leave it silent.
struct RouteRecovery {
    /// Route keys already replaced once after getting stuck.
    var replaced: Set<String> = []
    /// Route keys that got stuck again after a replacement: left untouched.
    var abandoned: Set<String> = []
    /// Apps whose failed route was already tried again after ``AppAudioModel/retryDelay``. An app
    /// gets that try back when the outputs change, after sleep, or once a route of its has played.
    var retried: Set<String> = []
}

extension AppAudioModel {
    /// How often routes are checked. Two checks in a row without a new frame mean a route is
    /// stuck, so a healthy one must have started by the second: AirPods took up to 1.85 s to start
    /// playing in macOS's log, the Mac's own speakers 0.04 s. A stuck app is silent for two checks
    /// at most, which is why this isn't longer still.
    static let watchInterval: TimeInterval = 2.5
    /// How long to wait before trying a route that couldn't be built again: its output may not have
    /// been ready.
    static let retryDelay: TimeInterval = 0.5
    /// How long an app with only a volume change can be quiet before its route is released.
    static let quietRelease: TimeInterval = 15

    /// Builds, updates and removes routes so each app plays as its setting says.
    ///
    /// An app is routed while its setting needs it. A route already playing stays while the app
    /// plays, even back at 100%, because handing the audio back to macOS mid-sound drops out;
    /// it is released when the app goes quiet or is reset.
    ///
    /// An app with only a volume change is routed only while it plays: a route keeps the output
    /// running, the recording indicator on and the Mac awake, and can keep AirPods from moving
    /// to another device. Its route is released after ``quietRelease`` of quiet and built again
    /// when it plays. A muted app, or one sent to another output, keeps its route while quiet,
    /// so it never plays a moment where it shouldn't.
    func updateRoutes(_ groups: [String: Group], devices: AppAudioOutputs, skipping untouchable: Set<String>) {
        let now = now()
        for (id, record) in routes {
            guard let group = groups[id], !untouchable.contains(id), wantsRoute(id, group, now: now) else {
                routes.removeValue(forKey: id)
                record.route.stop()
                continue
            }
        }
        resting = Set(
            groups.filter { id, group in
                !untouchable.contains(id) && !failed.contains(id) && AppAudioRules.needsRoute(setting(id))
                    && !wantsRoute(id, group, now: now)
            }.keys)
        for (id, group) in groups
        where !untouchable.contains(id) && wantsRoute(id, group, now: now) && !failed.contains(id) {
            let setting = setting(id)
            guard
                let output = AppAudioRules.output(
                    for: setting, connected: devices.connected, defaultUID: devices.defaultUID)
            else { continue }
            let objects = group.processes.map(\.objectID).sorted()
            let key = "\(objects.map(String.init).joined(separator: ","))>\(output)"
            let gain = AppAudioRules.gain(setting)
            let isPlaying = group.processes.contains(where: \.isPlaying)
            if let record = routes[id], record.key == key {
                record.route.setGain(gain)
                routes[id]?.isPlaying = isPlaying
                if isPlaying { routes[id]?.lastPlayed = now }
                continue
            }
            let lastPlayed = isPlaying ? now : routes[id]?.lastPlayed ?? now
            routes.removeValue(forKey: id)?.route.stop()
            guard !recovery.abandoned.contains(key) else { continue }
            let plan = RoutePlan(
                objects: objects, output: output, key: key, gain: gain, isPlaying: isPlaying, lastPlayed: lastPlayed)
            build(id, group: group, plan: plan)
        }
        failedApps = groups.filter { failed.contains($0.key) }.map(\.value.identity.name)
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private func wantsRoute(_ id: String, _ group: Group, now: Date) -> Bool {
        let setting = setting(id)
        let isPlaying = group.processes.contains(where: \.isPlaying)
        if let record = routes[id] {
            if isPlaying { return true }
            guard AppAudioRules.needsRoute(setting) else { return false }
            return !AppAudioRules.restsWhileQuiet(setting)
                || now.timeIntervalSince(record.lastPlayed) < Self.quietRelease
        }
        return AppAudioRules.needsRoute(setting) && (isPlaying || !AppAudioRules.restsWhileQuiet(setting))
    }

    /// Whether a route has been quiet long enough to be released.
    private func isDueForRelease(_ id: String, _ record: RouteRecord, now: Date) -> Bool {
        !record.isPlaying && AppAudioRules.restsWhileQuiet(setting(id))
            && now.timeIntervalSince(record.lastPlayed) >= Self.quietRelease
    }

    /// What a route is to be built from.
    private struct RoutePlan {
        let objects: [AudioObjectID]
        let output: String
        let key: String
        let gain: Float
        let isPlaying: Bool
        let lastPlayed: Date
    }

    private func build(_ id: String, group: Group, plan: RoutePlan) {
        let appDevices = Array(Set(group.processes.flatMap(\.outputDeviceIDs))).sorted()
        do {
            let route = try system.route(
                processObjectIDs: plan.objects, appDevices: appDevices, outputUID: plan.output, gain: plan.gain,
                onConfigurationChange: { [weak self] in self?.configurationChanged(id) })
            routes[id] = RouteRecord(
                route: route, key: plan.key, isPlaying: plan.isPlaying, lastPlayed: plan.lastPlayed)
        } catch {
            failed.insert(id)
            retryLater(id)
            Self.logger.error("Couldn't route \(id, privacy: .public): \(String(describing: error), privacy: .public)")
        }
    }

    /// A route's format changed under it: it is rebuilt for the new one.
    func configurationChanged(_ id: String) {
        routes.removeValue(forKey: id)?.route.stop()
        refresh()
    }

    // MARK: - Failed routes

    /// Tries `id` once more in a moment. Until then, and if that fails too, its audio is left to
    /// macOS: only another ``retryFailed(ifChanged:)``, sleep or a change by the user tries again.
    private func retryLater(_ id: String) {
        guard recovery.retried.insert(id).inserted else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.retryDelay) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.failed.remove(id) != nil else { return }
                self.refresh()
            }
        }
    }

    /// Gives every failed route a fresh chance when the outputs aren't what they were at the last
    /// refresh. Gauge's own routes aren't among them, so building one doesn't count as a change.
    func retryFailed(ifChanged outputs: AppAudioOutputs) {
        defer { lastOutputs = outputs }
        guard let lastOutputs, lastOutputs != outputs else { return }
        failed = []
        recovery.retried = []
    }

    // MARK: - Stuck routes

    /// Checks routes for being stuck while any app is routed.
    func updateWatching() {
        guard !routes.isEmpty else {
            stopWatching()
            return
        }
        guard watchTimer == nil else { return }
        let timer = Timer(timeInterval: Self.watchInterval, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkRoutes() }
        }
        RunLoop.main.add(timer, forMode: .common)
        watchTimer = timer
    }

    func stopWatching() {
        watchTimer?.invalidate()
        watchTimer = nil
    }

    /// A route whose app played through a whole check without the route playing a frame is
    /// stuck (after sleep, a wedged device): it is removed at once, which unmutes the app, and
    /// built again. A second time for the same processes and output, the app is left untouched.
    /// A route quiet for ``quietRelease`` is released here too, when nothing else refreshed.
    func checkRoutes() {
        let now = now()
        var stuck: [String] = []
        for (id, record) in routes {
            let frames = record.route.renderedFrames
            if record.isPlaying, let last = record.lastFrames {
                if last == frames { stuck.append(id) } else { recovery.retried.remove(id) }
            }
            routes[id]?.lastFrames = record.isPlaying ? frames : nil
        }
        guard !stuck.isEmpty else {
            if routes.contains(where: { isDueForRelease($0.key, $0.value, now: now) }) { refresh() }
            return
        }
        for id in stuck {
            guard let record = routes.removeValue(forKey: id) else { continue }
            record.route.stop()
            if recovery.replaced.insert(record.key).inserted == false {
                recovery.abandoned.insert(record.key)
                Self.logger.error("Left \(id, privacy: .public) untouched: its route keeps getting stuck")
            }
        }
        refresh()
    }
}
