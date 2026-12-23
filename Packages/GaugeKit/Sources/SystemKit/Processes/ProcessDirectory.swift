import Darwin
import Foundation
import os

/// Finds which app every running process belongs to, for the process lists.
///
/// A process belongs to an app when its executable lies inside the app's bundle (the
/// outermost one, for helpers with a bundle of their own), or when it is a helper macOS
/// provides, such as a WebKit process, and macOS holds the app responsible for it.
///
/// A command-line tool belongs to no app, not even the terminal or editor it was started
/// from. That goes for a tool kept in some app's bundle too: a compiler run from Terminal
/// isn't Xcode at work. macOS holds the app a tool was started from responsible for it.
/// Some tools, such as Python, are even an app bundle's main executable; those are told from
/// apps by whether macOS lists them as one. So two scripts are two rows, each quit by itself.
///
/// Keep one directory per process list and call ``owners()`` with each sample while the list
/// is on screen: a process's path and owner are looked up once and remembered for as long as
/// it runs. The calls block, so make them off the main thread, beside the sample's own reads.
public final class ProcessDirectory: Sendable {
    /// What was looked up for one process.
    private struct Entry: Sendable {
        /// The command the process ran then; another one means it now runs another executable.
        let command: String
        let path: String?
        /// The app whose bundle the executable lies in.
        let bundle: String?
        /// The process responsible for it, looked up for macOS's own helpers and for
        /// executables in an app's bundle.
        var responsible: ProcessIdentity?
        /// Whether it runs its bundle's main executable and macOS lists it as an app.
        var isListedApp = false
    }

    private struct Cache: Sendable {
        var entries: [ProcessIdentity: Entry] = [:]
        var bundles: [String: AppBundleInfo] = [:]
    }

    private let inspector: any ProcessInspecting
    private let ownPID: Int32
    private let userID: UInt32
    private let cache = OSAllocatedUnfairLock(initialState: Cache())

    /// Creates a directory asking `inspector`. `ownPID` is Gauge's own process and `userID`
    /// the user it runs as; tests pass their own.
    public init(
        inspector: any ProcessInspecting = SystemProcessInspector(), ownPID: Int32 = getpid(),
        userID: UInt32 = getuid()
    ) {
        self.inspector = inspector
        self.ownPID = ownPID
        self.userID = userID
    }

    /// The owners of the processes running now.
    public func owners() -> ProcessOwners {
        let records = inspector.processes()
        let windows = inspector.windowOwners()
        return cache.withLock { cache in
            update(&cache, with: records)
            return makeOwners(records, windows: windows, cache: cache)
        }
    }

    /// Whether `path` is a helper macOS provides to apps: an XPC service in the system's own
    /// frameworks. Everything else there is a daemon, an app or a tool in its own right.
    static func isSystemHelper(_ path: String) -> Bool {
        path.hasPrefix("/System/") && path.contains(".xpc/")
    }

    // MARK: - Looking up

    /// Looks up the processes and apps not seen before and forgets those that are gone.
    private func update(_ cache: inout Cache, with records: [ProcessRecord]) {
        let live = Dictionary(records.map { ($0.identity.pid, $0.identity) }, uniquingKeysWith: { first, _ in first })
        var entries: [ProcessIdentity: Entry] = [:]
        for record in records {
            entries[record.identity] = entry(for: record, known: cache.entries[record.identity], live: live)
        }
        let apps = Set(entries.values.compactMap(\.bundle))
        var bundles = cache.bundles.filter { apps.contains($0.key) }
        for app in apps where bundles[app] == nil {
            bundles[app] = inspector.appBundle(at: app)
        }
        // An app is listed a moment after it starts, so one that isn't yet is asked about again.
        for (process, entry) in entries where !entry.isListedApp {
            guard let bundle = entry.bundle, Self.isMain(entry.path, of: bundles[bundle]) else { continue }
            entries[process]?.isListedApp = inspector.isListedApp(process.pid)
        }
        cache = Cache(entries: entries, bundles: bundles)
    }

    private func entry(for record: ProcessRecord, known: Entry?, live: [Int32: ProcessIdentity]) -> Entry {
        if var known, known.command == record.command {
            // An owner that has exited owns nothing any more: ask again who does.
            if let owner = known.responsible, live[owner.pid] != owner {
                known.responsible = responsible(for: record.identity, live: live)
            }
            return known
        }
        let path = inspector.executablePath(of: record.identity.pid)
        let bundle = path.flatMap(ProcessOwner.outermostApp(containing:))
        let hasOwner = bundle != nil || path.map(Self.isSystemHelper) == true
        return Entry(
            command: record.command, path: path, bundle: bundle,
            responsible: hasOwner ? responsible(for: record.identity, live: live) : nil)
    }

    /// The running process responsible for `process`. One that started later was given the pid
    /// of the real owner, which has exited.
    private func responsible(for process: ProcessIdentity, live: [Int32: ProcessIdentity]) -> ProcessIdentity? {
        guard let pid = inspector.responsiblePID(for: process.pid), let owner = live[pid],
            owner.startedAt <= process.startedAt
        else { return nil }
        return owner
    }

    // MARK: - Summing up

    /// The app `record`'s process belongs to, or nil.
    private static func app(
        of record: ProcessRecord, among records: [Int32: ProcessRecord], cache: Cache,
        depth: Int = ProcessOwner.parentSearchDepth
    ) -> String? {
        guard let entry = cache.entries[record.identity] else { return nil }
        let responsible = entry.responsible.flatMap { cache.entries[$0] }
        guard let bundle = entry.bundle else { return responsible?.bundle }
        if responsible == nil || responsible?.bundle == bundle || entry.isListedApp { return bundle }
        // Started from another app, a script or a remote login: a tool, unless it is at work for
        // the app around it.
        guard depth > 0, let parent = records[record.parentPID], cache.entries[parent.identity]?.bundle == bundle
        else { return nil }
        return app(of: parent, among: records, cache: cache, depth: depth - 1)
    }

    /// Whether `path` is the app's main executable.
    private static func isMain(_ path: String?, of app: AppBundleInfo?) -> Bool {
        guard let path, let executable = app?.executablePath else { return false }
        return path.caseInsensitiveCompare(executable) == .orderedSame
    }

    private func makeOwners(_ records: [ProcessRecord], windows: WindowOwners, cache: Cache) -> ProcessOwners {
        let recordsByPID = Dictionary(records.map { ($0.identity.pid, $0) }, uniquingKeysWith: { first, _ in first })
        var recordsByApp: [String: [ProcessRecord]] = [:]
        for record in records {
            guard let app = Self.app(of: record, among: recordsByPID, cache: cache) else { continue }
            recordsByApp[app, default: []].append(record)
        }
        recordsByApp = recordsByApp.filter { !Self.areSeparateRuns($0.value, cache: cache) }
        let appsByPID = recordsByApp.reduce(into: [Int32: String]()) { apps, item in
            for record in item.value { apps[record.identity.pid] = item.key }
        }
        var processes: [Int32: ProcessOwners.Process] = [:]
        for record in records {
            let path = cache.entries[record.identity]?.path
            processes[record.identity.pid] = ProcessOwners.Process(
                identity: record.identity, executablePath: path, appPath: appsByPID[record.identity.pid],
                mayQuit: ProcessProtection.allowsQuitting(record, executablePath: path, ownPID: ownPID, userID: userID))
        }
        let apps = recordsByApp.reduce(into: [String: ProcessOwners.App]()) { apps, item in
            let info = cache.bundles[item.key] ?? AppBundleInfo(name: item.key, executablePath: nil)
            apps[item.key] = app(at: item.key, info: info, records: item.value, windows: windows, cache: cache)
        }
        return ProcessOwners(processes: processes, apps: apps)
    }

    /// Describes one running app from `records`, the processes that belong to it.
    private func app(
        at path: String, info: AppBundleInfo, records: [ProcessRecord], windows: WindowOwners, cache: Cache
    ) -> ProcessOwners.App {
        let mains = Self.mainProcesses(among: records, cache: cache)
        let ownMains = mains.filter { $0.userID == userID }.map(\.identity)
        let windowPIDs = info.isAgent ? windows.onScreen : windows.all
        let hasWindows = records.contains { windowPIDs.contains($0.identity.pid) }

        // Quitting the app's main process ends its helpers too. With no main process left,
        // what still runs from its bundle is asked one by one. A run of the main executable
        // that macOS doesn't list, beside one it does, is at work for something else.
        let listed = mains.filter { cache.entries[$0.identity]?.isListedApp == true }
        let candidates = mains.isEmpty ? records.filter { cache.entries[$0.identity]?.bundle == path } : mains
        let ending = listed.isEmpty ? candidates : listed
        let isEssential = candidates.contains {
            ProcessProtection.isEssential($0, executablePath: cache.entries[$0.identity]?.path, ownPID: ownPID)
        }
        return ProcessOwners.App(
            name: info.name, mainPIDs: Set(mains.map(\.identity.pid)), showTargets: hasWindows ? ownMains : [],
            quitTargets: isEssential ? [] : ending.filter { $0.userID == userID }.map(\.identity))
    }

    /// Whether `records`, the processes of one app bundle, are several runs of a command-line
    /// program and not one app: its main executable runs more than once, and macOS lists none.
    private static func areSeparateRuns(_ records: [ProcessRecord], cache: Cache) -> Bool {
        let mains = mainProcesses(among: records, cache: cache)
        return mains.count > 1 && !mains.contains { cache.entries[$0.identity]?.isListedApp == true }
    }

    /// The processes running the app's main executable: one, or one per copy of the app opened.
    /// Helpers an app starts from its own main executable don't count.
    private static func mainProcesses(among records: [ProcessRecord], cache: Cache) -> [ProcessRecord] {
        let candidates = records.filter { record in
            guard let entry = cache.entries[record.identity], let bundle = entry.bundle else { return false }
            return isMain(entry.path, of: cache.bundles[bundle])
        }
        let pids = Set(candidates.map(\.identity.pid))
        return candidates.filter { !pids.contains($0.parentPID) }
    }
}
