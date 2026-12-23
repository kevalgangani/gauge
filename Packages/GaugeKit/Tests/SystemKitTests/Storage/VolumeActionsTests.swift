import DiskArbitration
import Foundation
import Testing

@testable import SystemKit

/// Pins how macOS's failures are read. Nothing here acts on a disk.
@Suite struct VolumeActionErrorTests {
    private func unmountError(_ code: Int, _ userInfo: [String: Any] = [:]) -> VolumeActionError {
        VolumeActionError(unmount: NSError(domain: NSCocoaErrorDomain, code: code, userInfo: userInfo))
    }

    /// As macOS reports a file held open on the disk being ejected.
    @Test func aBusyVolumeNamesItsProcess() {
        let error = unmountError(
            769,
            [
                NSFileManagerUnmountDissentingProcessIdentifierErrorKey: 512,
                NSURLErrorKey: URL(fileURLWithPath: "/Volumes/Backup", isDirectory: true),
                NSUnderlyingErrorKey: NSError(domain: NSMachErrorDomain, code: 49168),
            ])
        #expect(error == .inUse(pid: 512, mountPoint: "/Volumes/Backup"))
        #expect(unmountError(769) == .inUse(pid: nil, mountPoint: nil))
        #expect(
            unmountError(768, [NSFileManagerUnmountDissentingProcessIdentifierErrorKey: 0])
                == .inUse(pid: nil, mountPoint: nil))
    }

    @Test func theUnderlyingStatusExplainsAnUnknownError() {
        func error(_ code: Int) -> VolumeActionError {
            unmountError(768, [NSUnderlyingErrorKey: NSError(domain: NSMachErrorDomain, code: code)])
        }
        #expect(error(49168) == .inUse(pid: nil, mountPoint: nil))
        #expect(error(0xC001) == .notPermitted)
        #expect(error(kDAReturnNotPrivileged) == .notPermitted)
        // The same status, read as an unsigned number.
        #expect(error(0xF8DA_0009) == .notPermitted)
        #expect(error(kDAReturnError) == .failed(code: 768))
        #expect(unmountError(768) == .failed(code: 768))
        #expect(unmountError(4) == .notFound)
        #expect(unmountError(260) == .notFound)
    }

    @Test(
        arguments: [
            (kDAReturnBusy, .inUse(pid: nil, mountPoint: nil)),
            (kDAReturnExclusiveAccess, .inUse(pid: nil, mountPoint: nil)),
            (kDAReturnNotPermitted, .notPermitted), (kDAReturnNotPrivileged, .notPermitted),
            (kDAReturnNotFound, .notFound), (kDAReturnNotMounted, .notFound), (kDAReturnBadArgument, .notFound),
            (0xC04D, .locked),
            (kDAReturnError, .failed(code: kDAReturnError)), (0xC010, .inUse(pid: nil, mountPoint: nil)),
            (0xC001, .notPermitted), (0xC00D, .notPermitted), (0xC002, .notFound), (0xC005, .failed(code: 0xC005)),
        ] as [(Int, VolumeActionError)])
    func aStatusIsRead(status: Int, error: VolumeActionError) throws {
        #expect(VolumeActionError(status: try #require(DAReturn(exactly: status))) == error)
    }

    /// Checked on the rule alone: no test asks macOS to unmount anything.
    @Test func macOSsOwnVolumesAreRefused() {
        for path in ["/", "//", "/System", "/System/Volumes/Data", "/Volumes/.."] {
            #expect(!SystemVolumeActions.mayUnmount(path))
        }
        #expect(SystemVolumeActions.mayUnmount("/Volumes/Backup"))
    }
}
