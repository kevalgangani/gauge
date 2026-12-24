import AppKit
import Darwin

/// Finds which app a process belongs to: what plays audio, keeps a disk busy or uses the processor is
/// often a helper, such as a browser's audio service or a WebKit process working for Safari or Mail.
public enum ProcessOwner {
    /// The process macOS holds responsible for `pid` (its app, for a helper or XPC service), or
    /// nil when it is `pid` itself or can't be told. Uses the private
    /// `responsibility_get_pid_responsible_for_pid`, looked up at run time so its absence only
    /// skips this step (see PRIVATE_APIS.md).
    public static func responsiblePID(for pid: pid_t) -> pid_t? {
        guard let lookup = responsibleLookup else { return nil }
        let owner = lookup(pid)
        return owner > 0 && owner != pid ? owner : nil
    }

    /// The path of `pid`'s executable, or nil.
    public static func executablePath(_ pid: pid_t) -> String? {
        var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN) * 4)
        let length = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard length > 0 else { return nil }
        return String(bytes: buffer.prefix(Int(length)).map { UInt8(bitPattern: $0) }, encoding: .utf8)
    }

    /// The outermost `.app` bundle that `path` lies in, or nil: for a helper deep inside an app
    /// (`Google Chrome.app/…/Helpers/Google Chrome Helper.app/…`) it is the app itself.
    public static func outermostApp(containing path: String) -> String? {
        let components = (path as NSString).pathComponents
        guard let index = components.firstIndex(where: { $0.hasSuffix(".app") }) else { return nil }
        return NSString.path(withComponents: Array(components[...index]))
    }

    /// The app with a Dock icon that `pid` works for, as
    /// ``regularAppOwner(of:responsible:isRegularApp:parent:)`` finds it; nil for a daemon or a menu bar app.
    public static func regularApp(of pid: pid_t) -> NSRunningApplication? {
        regularAppOwner(
            of: pid, responsible: responsiblePID(for: pid),
            isRegularApp: { NSRunningApplication(processIdentifier: $0)?.activationPolicy == .regular },
            parent: parentPID
        )
        .flatMap(NSRunningApplication.init(processIdentifier:))
    }

    /// How many parents up a search goes: twice the longest way to `launchd` measured, 8 steps,
    /// among the 1,000 or so processes of a Mac in use. The longest way to a Dock app had 7.
    public static let parentSearchDepth = 16

    /// The app with a Dock icon that `pid` works for, as a person would name it, or nil for a
    /// daemon or a menu bar app.
    ///
    /// The first Dock app found counts, looking in this order:
    /// 1. `pid` itself, then its parents, nearest first. A process an app started is that app's,
    ///    whatever started the app: a browser opened from a terminal is still what plays, though
    ///    macOS then holds the terminal responsible for the browser's helpers.
    /// 2. `responsible`, the process macOS holds responsible for it, then that one's parents.
    ///    XPC services such as WebKit's are started by `launchd`, so their parents name no app.
    ///
    /// - Parameters:
    ///   - isRegularApp: Whether a process is an app with a Dock icon.
    ///   - parent: A process's parent; 0 or 1 (`launchd`) ends the way up.
    static func regularAppOwner(
        of pid: pid_t, responsible: pid_t?, isRegularApp: (pid_t) -> Bool, parent: (pid_t) -> pid_t
    ) -> pid_t? {
        // Nothing is looked at twice, so parents that go round in a circle end the search too.
        var seen: Set<pid_t> = []
        for start in [pid, responsible].compactMap({ $0 }) {
            var next = start
            for _ in 0...parentSearchDepth {
                guard next > 1, seen.insert(next).inserted else { break }
                if isRegularApp(next) { return next }
                next = parent(next)
            }
        }
        return nil
    }

    /// The parent of `pid`, or 0 when it can't be read.
    public static func parentPID(_ pid: pid_t) -> pid_t {
        var info = proc_bsdinfo()
        let size = Int32(MemoryLayout<proc_bsdinfo>.size)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, size) == size else { return 0 }
        return pid_t(info.pbi_ppid)
    }

    private typealias ResponsibleLookup = @convention(c) (pid_t) -> pid_t

    private static let responsibleLookup: ResponsibleLookup? = {
        guard let symbol = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "responsibility_get_pid_responsible_for_pid")
        else { return nil }
        return unsafeBitCast(symbol, to: ResponsibleLookup.self)
    }()
}
