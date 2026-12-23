import Darwin

extension Processes {
    /// Asks a process that isn't an app to end (`SIGTERM`), or ends it at once with `force`
    /// (`SIGKILL`). Returns whether macOS accepted the signal; it refuses for other users'
    /// processes. Check first that the pid is still the process meant.
    public static func end(_ pid: Int32, force: Bool) -> Bool {
        end(pid, force: force, send: kill)
    }

    /// Sends the signal with `send`; tests pass their own, so none of them signals anything.
    static func end(_ pid: Int32, force: Bool, send: (Int32, Int32) -> Int32) -> Bool {
        // 0 and negative pids mean whole groups of processes, and 1 is launchd.
        guard pid > 1 else { return false }
        return send(pid, force ? SIGKILL : SIGTERM) == 0
    }
}
