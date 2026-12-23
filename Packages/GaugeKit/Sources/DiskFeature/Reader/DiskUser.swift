import AppKit
import SystemKit

/// Who is using a disk that couldn't be ejected, in words for the user.
enum DiskUser: Equatable, Sendable {
    /// An app, or a process that belongs to none, by name.
    case app(String)
    /// macOS itself, for a disk image stored on the disk.
    case diskImage

    /// The helpers that keep a disk image open.
    private static let diskImageHelpers: Set<String> = ["diskimages-helper", "diskimagesiod"]

    /// Finds who the process `pid` is: the Dock app it belongs to, such as Terminal for a
    /// command running in it, else the app it lies in, else its own name; nil when it is gone.
    @MainActor static func find(_ pid: pid_t) -> DiskUser? {
        let owner = ProcessOwner.regularAppOwner(
            of: pid, responsible: ProcessOwner.responsiblePID(for: pid),
            isRegularApp: { NSRunningApplication(processIdentifier: $0)?.activationPolicy == .regular },
            parent: ProcessOwner.parentPID)
        return DiskUser(
            executablePath: ProcessOwner.executablePath(pid),
            appName: owner.flatMap { NSRunningApplication(processIdentifier: $0)?.localizedName })
    }

    /// Names the process at `executablePath` that belongs to the app `appName`, if any. A disk
    /// image's helper is recognised first: macOS counts it to whichever app opened the image.
    init?(executablePath: String?, appName: String?) {
        let executable = executablePath.map { ($0 as NSString).lastPathComponent }
        if let executable, Self.diskImageHelpers.contains(executable) {
            self = .diskImage
        } else if let appName {
            self = .app(appName)
        } else if let app = executablePath.flatMap(ProcessOwner.outermostApp(containing:)) {
            self = .app(((app as NSString).lastPathComponent as NSString).deletingPathExtension)
        } else if let executable {
            self = .app(executable)
        } else {
            return nil
        }
    }
}
