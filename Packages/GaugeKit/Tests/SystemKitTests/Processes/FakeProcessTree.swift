import SystemKit
import os

/// A made-up set of running processes, changed by the test as processes come and go, which
/// counts what is looked up.
final class FakeProcessTree: ProcessInspecting {
    struct Process {
        var pid: Int32
        var path: String?
        var parent: Int32 = 1
        var responsible: Int32?
        var user: UInt32 = FakeProcessTree.user
        var startedAt: UInt64?
        var command: String?
        /// Whether macOS lists it as an app; asked only about an app's main executable.
        var isListed = true

        /// Processes start in the order of their pids unless the test says otherwise.
        var identity: ProcessIdentity { ProcessIdentity(pid: pid, startedAt: startedAt ?? UInt64(pid)) }
    }

    private struct State {
        var running: [Process]
        var windows = WindowOwners()
        var agents: Set<String> = []
        var pathLookups = 0
        var ownerLookups = 0
        var bundleLookups = 0
    }

    static let user: UInt32 = 501
    static let gauge: Int32 = 9_000

    private let state: OSAllocatedUnfairLock<State>

    init(_ running: [Process]) {
        state = OSAllocatedUnfairLock(initialState: State(running: running))
    }

    /// A directory for this tree, in which Gauge has the pid ``gauge``.
    var directory: ProcessDirectory { ProcessDirectory(inspector: self, ownPID: Self.gauge, userID: Self.user) }

    var running: [Process] {
        get { state.withLock { $0.running } }
        set { state.withLock { $0.running = newValue } }
    }

    func setWindows(onScreen: Set<Int32> = [], all: Set<Int32>) {
        state.withLock { $0.windows = WindowOwners(onScreen: onScreen, all: all) }
    }

    /// Makes the app at `path` one without a Dock icon.
    func makeAgent(_ path: String) {
        state.withLock { _ = $0.agents.insert(path) }
    }

    var pathLookups: Int { state.withLock { $0.pathLookups } }
    var ownerLookups: Int { state.withLock { $0.ownerLookups } }
    var bundleLookups: Int { state.withLock { $0.bundleLookups } }

    func processes() -> [ProcessRecord] { running.map(record) }

    func process(_ pid: Int32) -> ProcessRecord? { running.first { $0.pid == pid }.map(record) }

    func executablePath(of pid: Int32) -> String? {
        state.withLock {
            $0.pathLookups += 1
            return $0.running.first { $0.pid == pid }?.path
        }
    }

    func responsiblePID(for pid: Int32) -> Int32? {
        state.withLock {
            $0.ownerLookups += 1
            return $0.running.first { $0.pid == pid }?.responsible
        }
    }

    func isListedApp(_ pid: Int32) -> Bool { running.first { $0.pid == pid }?.isListed ?? false }

    /// Every app's main executable has the app's own name.
    func appBundle(at path: String) -> AppBundleInfo {
        state.withLock {
            $0.bundleLookups += 1
            let name = path.split(separator: "/").last.map { String($0.dropLast(4)) } ?? path
            return AppBundleInfo(
                name: name, executablePath: "\(path)/Contents/MacOS/\(name)", isAgent: $0.agents.contains(path))
        }
    }

    func windowOwners() -> WindowOwners { state.withLock { $0.windows } }

    private func record(_ process: Process) -> ProcessRecord {
        let name = process.path?.split(separator: "/").last.map(String.init) ?? "?"
        return ProcessRecord(
            identity: process.identity, parentPID: process.parent, userID: process.user,
            command: process.command ?? name)
    }
}

/// Paths as they look on a real Mac.
enum Paths {
    static let chrome = "/Applications/Google Chrome.app"
    static let chromeMain = chrome + "/Contents/MacOS/Google Chrome"
    static let chromeHelper =
        chrome + "/Contents/Frameworks/Google Chrome Framework.framework/Versions/1/Helpers/"
        + "Google Chrome Helper (Renderer).app/Contents/MacOS/Google Chrome Helper (Renderer)"
    static let safari = "/System/Volumes/Preboot/Cryptexes/App/System/Applications/Safari.app"
    static let safariMain = safari + "/Contents/MacOS/Safari"
    static let webKit =
        "/System/Volumes/Preboot/Cryptexes/OS/System/Library/Frameworks/WebKit.framework/Versions/A/XPCServices/"
        + "com.apple.WebKit.WebContent.xpc/Contents/MacOS/com.apple.WebKit.WebContent"
    static let python = "/opt/homebrew/Cellar/python/Frameworks/Python.framework/Versions/3/Resources/Python.app"
    static let pythonMain = python + "/Contents/MacOS/Python"
    static let terminal = "/System/Applications/Utilities/Terminal.app"
    static let terminalMain = terminal + "/Contents/MacOS/Terminal"
}

/// One reading of 1 per process in `tree`, listed by app, uncut.
func appRows(_ tree: FakeProcessTree, _ directory: ProcessDirectory? = nil) -> [ProcessListRow<Int>] {
    let samples = tree.running.map { ProcessSample(pid: $0.pid, name: "p\($0.pid)", value: 1) }
    return (directory ?? tree.directory).owners()
        .rows(for: samples, byApp: true, limit: .max, adding: +, rankedBy: { $0 })
}
