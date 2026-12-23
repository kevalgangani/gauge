import DiskArbitration
import Foundation

/// Ejects disks, disconnects network shares and mounts volumes.
///
/// A protocol so that tests act on a fake and never on a real disk.
public protocol VolumeActing: Sendable {
    /// Unmounts the volume at `mountPoint`. With `ejectingDisk`, it unmounts every volume of
    /// the physical disk it lies on and ejects that disk, or changes nothing if one is in use.
    /// Never forces: a volume in use stays mounted.
    func unmount(mountPoint: String, ejectingDisk: Bool) async throws(VolumeActionError)
    /// Mounts the volume with `bsdName`, such as `"disk4s1"`, where macOS puts it.
    func mount(bsdName: String) async throws(VolumeActionError)
}

/// Why a volume couldn't be ejected, disconnected or mounted.
public enum VolumeActionError: Error, Equatable, Sendable {
    /// The volume at `mountPoint`, which may be another one on the same disk, is in use by
    /// the process `pid`; each is `nil` when macOS doesn't say.
    case inUse(pid: pid_t?, mountPoint: String?)
    /// The volume is encrypted and has to be unlocked before it can be mounted.
    case locked
    /// macOS doesn't allow it, such as mounting a volume only an administrator may.
    case notPermitted
    /// The disk is no longer attached or the volume no longer mounted.
    case notFound
    /// Any other failure, with macOS's code for the log.
    case failed(code: Int)
}

/// Acts on real volumes: `FileManager` unmounts and ejects, Disk Arbitration mounts.
public struct SystemVolumeActions: VolumeActing {
    /// Creates it; nothing happens until a call.
    public init() {}

    /// Unmounts through `FileManager`, without letting macOS show its own alert: the caller
    /// explains a failure. Refuses the startup volume.
    public func unmount(mountPoint: String, ejectingDisk: Bool) async throws(VolumeActionError) {
        guard Self.mayUnmount(mountPoint) else { throw .notPermitted }
        let url = URL(fileURLWithPath: mountPoint, isDirectory: true)
        let options: FileManager.UnmountOptions =
            ejectingDisk ? [.allPartitionsAndEjectDisk, .withoutUI] : [.withoutUI]
        let failure: VolumeActionError? = await withCheckedContinuation { continuation in
            FileManager.default.unmountVolume(at: url, options: options) { error in
                continuation.resume(returning: error.map { VolumeActionError(unmount: $0 as NSError) })
            }
        }
        if let failure { throw failure }
    }

    /// Whether `mountPoint` may be unmounted at all: never the startup volume or macOS's own
    /// volumes under `/System`.
    static func mayUnmount(_ mountPoint: String) -> Bool {
        let path = URL(fileURLWithPath: mountPoint, isDirectory: true).standardizedFileURL.path
        return path != "/" && path != "/System" && !path.hasPrefix("/System/")
    }

    /// Mounts through a Disk Arbitration session of its own, which lives until macOS answers.
    public func mount(bsdName: String) async throws(VolumeActionError) {
        guard let session = DASessionCreate(kCFAllocatorDefault),
            let disk = DADiskCreateFromBSDName(kCFAllocatorDefault, session, bsdName)
        else { throw .notFound }
        let failure: VolumeActionError? = await withCheckedContinuation { continuation in
            let request = Unmanaged.passRetained(MountRequest(session: session, continuation: continuation))
            DASessionSetDispatchQueue(session, DispatchQueue(label: "Gauge.VolumeActions"))
            DADiskMount(
                disk, nil, DADiskMountOptions(kDADiskMountOptionDefault),
                { _, dissenter, context in
                    guard let context else { return }
                    Unmanaged<MountRequest>.fromOpaque(context).takeRetainedValue().finish(dissenter)
                }, request.toOpaque())
        }
        if let failure { throw failure }
    }
}

/// One mount in progress: its session, and who waits for the answer.
private final class MountRequest {
    private let session: DASession
    private let continuation: CheckedContinuation<VolumeActionError?, Never>

    init(session: DASession, continuation: CheckedContinuation<VolumeActionError?, Never>) {
        self.session = session
        self.continuation = continuation
    }

    /// Ends the session and reports the outcome: no dissenter means the volume is mounted.
    func finish(_ dissenter: DADissenter?) {
        DASessionSetDispatchQueue(session, nil)
        continuation.resume(returning: dissenter.map { VolumeActionError(status: DADissenterGetStatus($0)) })
    }
}

extension VolumeActionError {
    /// The marker of a BSD error inside a Mach status (`unix_err`); the low bits are `errno`.
    private static let unixErrorBase: Int32 = 0xC000
    private static let unixErrorMask: Int32 = 0x3FFF

    /// Reads a failure from `FileManager.unmountVolume(at:options:completionHandler:)`. The
    /// process in the way, the volume it uses and Disk Arbitration's own status come with it.
    init(unmount error: NSError) {
        let pid = (error.userInfo[NSFileManagerUnmountDissentingProcessIdentifierErrorKey] as? NSNumber)?.int32Value
        let isBusy = error.domain == NSCocoaErrorDomain && error.code == CocoaError.fileManagerUnmountBusy.rawValue
        if isBusy || pid != nil {
            let mountPoint = (error.userInfo[NSURLErrorKey] as? URL)?.standardizedFileURL.path
            self = .inUse(pid: pid.flatMap { $0 > 0 ? $0 : nil }, mountPoint: mountPoint)
            return
        }
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError,
            let status = Int32(exactly: underlying.code)
                ?? UInt32(exactly: underlying.code).map(Int32.init(bitPattern:))
        {
            let reason = VolumeActionError(status: status)
            if case .failed = reason {
            } else {
                self = reason
                return
            }
        }
        let missing = [CocoaError.fileNoSuchFile.rawValue, CocoaError.fileReadNoSuchFile.rawValue]
        let isMissing = error.domain == NSCocoaErrorDomain && missing.contains(error.code)
        self = isMissing ? .notFound : .failed(code: error.code)
    }

    /// Reads a Disk Arbitration status: one of its own codes, or a BSD error in Mach form.
    init(status: DAReturn) {
        switch Int(status) {
        case kDAReturnBusy, kDAReturnExclusiveAccess: self = .inUse(pid: nil, mountPoint: nil)
        case kDAReturnNotPermitted, kDAReturnNotPrivileged: self = .notPermitted
        // Mounting a BSD name that no disk has any more is a "bad argument".
        case kDAReturnNotFound, kDAReturnNotMounted, kDAReturnBadArgument: self = .notFound
        default:
            guard status & ~Self.unixErrorMask == Self.unixErrorBase else {
                self = .failed(code: Int(status))
                return
            }
            switch status & Self.unixErrorMask {
            case EBUSY: self = .inUse(pid: nil, mountPoint: nil)
            case EPERM, EACCES: self = .notPermitted
            case ENOENT, ENXIO, ENODEV: self = .notFound
            // What mounting a locked APFS volume answers; seen on macOS 27.
            case ENOLCK: self = .locked
            default: self = .failed(code: Int(status))
            }
        }
    }
}
