/// Which processes Gauge never offers to quit.
enum ProcessProtection {
    /// The executables the login session runs on: ending one logs the user out at once.
    static let sessionExecutables: Set<String> = ["launchd", "loginwindow", "WindowServer"]

    /// Whether the user may quit `process`: it runs as `userID`, isn't Gauge (`ownPID`) and
    /// isn't one the login session runs on.
    static func allowsQuitting(
        _ process: ProcessRecord, executablePath: String?, ownPID: Int32, userID: UInt32
    ) -> Bool {
        process.userID == userID && !isEssential(process, executablePath: executablePath, ownPID: ownPID)
    }

    /// Whether `process` is Gauge itself or one the login session runs on.
    static func isEssential(_ process: ProcessRecord, executablePath: String?, ownPID: Int32) -> Bool {
        let name = executablePath?.split(separator: "/").last.map(String.init) ?? process.command
        return process.identity.pid <= 1 || process.identity.pid == ownPID || sessionExecutables.contains(name)
    }
}
