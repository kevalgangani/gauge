import AppKit
import CoreFoundation
import CoreGraphics
import Darwin
import Foundation

/// One run of a process. The start time tells it apart from a later process given the same pid.
public struct ProcessIdentity: Sendable, Hashable {
    /// Process identifier.
    public let pid: Int32
    /// When it started, in microseconds since 1970.
    public let startedAt: UInt64

    /// Creates an identity.
    public init(pid: Int32, startedAt: UInt64) {
        self.pid = pid
        self.startedAt = startedAt
    }
}

/// What the kernel's process table says about one process, whoever owns it.
public struct ProcessRecord: Sendable, Equatable {
    /// Which run of which pid this is.
    public let identity: ProcessIdentity
    /// The process that started it, or 1 once that has exited.
    public let parentPID: Int32
    /// The user it runs as.
    public let userID: UInt32
    /// The executable's file name, cut to 16 bytes. It changes when the process runs another
    /// executable in place of its own.
    public let command: String

    /// Creates a record.
    public init(identity: ProcessIdentity, parentPID: Int32, userID: UInt32, command: String) {
        self.identity = identity
        self.parentPID = parentPID
        self.userID = userID
        self.command = command
    }
}

/// What an app bundle says about itself.
public struct AppBundleInfo: Sendable, Equatable {
    /// The app's name as Finder shows it, without ".app".
    public let name: String
    /// The path of its main executable, or nil when its Info.plist doesn't tell.
    public let executablePath: String?
    /// Whether it runs without a Dock icon (a menu bar app or a background helper).
    public let isAgent: Bool

    /// Creates a description.
    public init(name: String, executablePath: String?, isAgent: Bool = false) {
        self.name = name
        self.executablePath = executablePath
        self.isAgent = isAgent
    }
}

/// The processes that have ordinary windows.
public struct WindowOwners: Sendable, Equatable {
    /// The pids with a window on screen now.
    public let onScreen: Set<Int32>
    /// The pids with any window, also minimized, hidden or on another desktop.
    public let all: Set<Int32>

    /// Creates the two sets.
    public init(onScreen: Set<Int32> = [], all: Set<Int32> = []) {
        self.onScreen = onScreen
        self.all = all
    }
}

/// Answers what ``ProcessDirectory`` asks of the system; tests pass a made-up process tree.
/// Calls may block, so they belong off the main thread, except ``process(_:)``, which is one
/// quick kernel call.
public protocol ProcessInspecting: Sendable {
    /// Every running process, of every user.
    func processes() -> [ProcessRecord]
    /// The process running as `pid` now, or nil.
    func process(_ pid: Int32) -> ProcessRecord?
    /// The path of `pid`'s executable, or nil.
    func executablePath(of pid: Int32) -> String?
    /// The process macOS holds responsible for `pid`, or nil when that is `pid` itself.
    func responsiblePID(for pid: Int32) -> Int32?
    /// Whether macOS lists `pid` among the running apps. A command-line program kept in an app
    /// bundle, as Python and other tools are, isn't listed, though it runs the bundle's main
    /// executable.
    func isListedApp(_ pid: Int32) -> Bool
    /// The app bundle at `path`.
    func appBundle(at path: String) -> AppBundleInfo
    /// The processes that have windows.
    func windowOwners() -> WindowOwners
}

/// Asks the kernel, the window server and the apps' bundles. It needs no privileges or
/// permissions.
public struct SystemProcessInspector: ProcessInspecting {
    /// Creates an inspector.
    public init() {}

    /// The kernel's process table (`KERN_PROC_ALL`), in one call.
    public func processes() -> [ProcessRecord] {
        Self.table([CTL_KERN, KERN_PROC, KERN_PROC_ALL]).compactMap(Self.record)
    }

    /// The table's entry for one pid (`KERN_PROC_PID`).
    public func process(_ pid: Int32) -> ProcessRecord? {
        Self.table([CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]).first.flatMap(Self.record)
    }

    /// `proc_pidpath`, which answers for other users' processes too.
    public func executablePath(of pid: Int32) -> String? { ProcessOwner.executablePath(pid) }

    /// ``ProcessOwner/responsiblePID(for:)``.
    public func responsiblePID(for pid: Int32) -> Int32? { ProcessOwner.responsiblePID(for: pid) }

    /// Asks Launch Services, which takes under 10 µs. `NSRunningApplication` may be used on any thread.
    public func isListedApp(_ pid: Int32) -> Bool { NSRunningApplication(processIdentifier: pid) != nil }

    /// Reads the bundle's Info.plist, and its name from Finder's.
    public func appBundle(at path: String) -> AppBundleInfo {
        let name = FileManager.default.displayName(atPath: path)
        // Not `Bundle`, which keeps every bundle it has opened for good.
        let url = URL(filePath: path, directoryHint: .isDirectory)
        let info = CFBundleCopyInfoDictionaryInDirectory(url as CFURL) as? [String: Any] ?? [:]
        let executable = info["CFBundleExecutable"] as? String
        return AppBundleInfo(
            name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name,
            executablePath: executable.map { path + "/Contents/MacOS/" + $0 },
            isAgent: Self.isTrue(info["LSUIElement"]) || Self.isTrue(info["LSBackgroundOnly"]))
    }

    /// The owners of the window server's windows at the ordinary level. Who owns a window and
    /// its level need no Screen Recording permission; titles, which would, are not read.
    public func windowOwners() -> WindowOwners {
        let windows = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[CFString: Any]] ?? []
        let normal = windows.filter { $0[kCGWindowLayer] as? Int == 0 }
        func owners(_ windows: [[CFString: Any]]) -> Set<Int32> {
            Set(windows.compactMap { $0[kCGWindowOwnerPID] as? Int32 })
        }
        return WindowOwners(
            onScreen: owners(normal.filter { $0[kCGWindowIsOnscreen] as? Bool == true }), all: owners(normal))
    }

    /// An Info.plist switch, which apps write as a boolean, a number or a string.
    private static func isTrue(_ value: Any?) -> Bool {
        if let text = value as? String { return ["1", "YES", "TRUE"].contains(text.uppercased()) }
        return (value as? Bool) ?? false
    }

    private static func table(_ name: [Int32]) -> [kinfo_proc] {
        var mib = name
        var size = 0
        guard sysctl(&mib, UInt32(mib.count), nil, &size, nil, 0) == 0, size > 0 else { return [] }
        // Room for processes started between the two calls.
        let stride = MemoryLayout<kinfo_proc>.stride
        var entries = [kinfo_proc](repeating: kinfo_proc(), count: size / stride + 32)
        size = entries.count * stride
        guard sysctl(&mib, UInt32(mib.count), &entries, &size, nil, 0) == 0 else { return [] }
        return Array(entries.prefix(size / stride))
    }

    private static func record(_ entry: kinfo_proc) -> ProcessRecord? {
        let process = entry.kp_proc
        guard process.p_pid > 0 else { return nil }
        let started = process.p_starttime
        let command = withUnsafeBytes(of: process.p_comm) { bytes in
            // Lossy UTF-8 on purpose: the kernel can cut the name inside a character.
            // swiftlint:disable:next optional_data_string_conversion
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
        return ProcessRecord(
            identity: ProcessIdentity(
                pid: process.p_pid,
                startedAt: UInt64(max(started.tv_sec, 0)) * 1_000_000 + UInt64(max(started.tv_usec, 0))),
            parentPID: entry.kp_eproc.e_ppid, userID: entry.kp_eproc.e_ucred.cr_uid, command: command)
    }
}
