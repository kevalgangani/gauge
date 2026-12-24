import SystemKit
import Testing

@testable import DiskFeature

/// Pins which rows offer Eject or Disconnect, and what goes with an ejected disk.
@Suite struct VolumeActionTests {
    @Test func onlyVolumesOutsideTheMacOfferAButton() {
        let system = volume("Macintosh HD", id: "/", startup: true, driveID: 1)
        let data = volume("Data", kind: .internal, driveID: 1)
        let usb = volume("USB", kind: .external, removable: true, driveID: 2)
        // Fixed media, which macOS doesn't call ejectable, is ejected all the same.
        let drive = volume("Drive", kind: .external, removable: false, driveID: 3)
        let image = volume("Image", kind: .diskImage, driveID: 4)
        let share = volume("Share", kind: .network)
        let all = [system, data, usb, drive, image, share]
        #expect(all.map { VolumeAction(for: $0, among: all) } == [nil, nil, .eject, .eject, .eject, .disconnect])
    }

    /// A Mac started from an external disk never offers to eject it, whichever volume is asked.
    @Test func theDiskMacOSRunsFromIsNeverEjected() {
        let system = volume("External macOS", id: "/", kind: .external, startup: true, driveID: 7)
        let sibling = volume("Projects", kind: .external, driveID: 7)
        let other = volume("Backup", kind: .external, driveID: 8)
        let all = [system, sibling, other]
        #expect(all.map { VolumeAction(for: $0, among: all) } == [nil, nil, .eject])
    }

    @Test func aDiskThatAlsoHoldsAnInternalVolumeIsNeverEjected() {
        let odd = volume("Odd", kind: .external, driveID: 5)
        let builtIn = volume("Built in", kind: .internal, driveID: 5)
        #expect(VolumeAction(for: odd, among: [odd, builtIn]) == nil)
    }

    @Test func siblingsAreTheOtherVolumesOfTheSameDisk() {
        let a = volume("A", kind: .external, driveID: 2)
        let b = volume("B", kind: .external, driveID: 2)
        let c = volume("C", kind: .external, driveID: 3)
        let unknown = volume("D", kind: .external)
        let share = volume("E", kind: .network)
        let all = [a, b, c, unknown, share]
        #expect(VolumeAction.siblings(of: a, in: all) == [b])
        #expect(VolumeAction.siblings(of: c, in: all).isEmpty)
        #expect(VolumeAction.siblings(of: unknown, in: all).isEmpty)
        #expect(VolumeAction.siblings(of: share, in: all).isEmpty)
    }
}

@Suite struct VolumeActionTextTests {
    private func text(
        _ error: VolumeActionError, _ action: VolumeAction = .eject, busyName: String? = nil, user: DiskUser? = nil
    ) -> String {
        VolumeActionText.failure(error, action: action, name: "Backup", busyName: busyName, user: user)
    }

    @Test func aDiskInUseNamesItsUser() {
        let busy = VolumeActionError.inUse(pid: 5, mountPoint: nil)
        #expect(
            text(busy, user: .app("Preview"))
                == "Preview is using “Backup”. Quit the app or close the files on that disk, then try again.")
        #expect(
            text(busy, busyName: "Photos", user: .app("Preview"))
                == "Preview is using “Photos”. Quit the app or close the files on that disk, then try again.")
        #expect(text(busy) == "“Backup” is in use. Close its files, then try again.")
        #expect(
            text(busy, user: .diskImage)
                == "A disk image stored on “Backup” is open. Eject it first, then try again.")
    }

    @Test func otherFailuresSayWhatFailed() {
        #expect(text(.failed(code: 768)) == "“Backup” couldn't be ejected.")
        #expect(text(.failed(code: 768), .disconnect) == "“Backup” couldn't be disconnected.")
        #expect(text(.failed(code: 768), .mount) == "“Backup” couldn't be mounted.")
        #expect(text(.inUse(pid: nil, mountPoint: nil), .mount) == "“Backup” couldn't be mounted.")
        #expect(text(.locked, .mount) == "“Backup” is encrypted. Unlock it in Disk Utility first.")
        #expect(text(.notPermitted, .mount) == "macOS says you don't have permission to do this.")
        #expect(text(.notFound) == "“Backup” is no longer connected.")
    }

    @Test func buttonsAndTheQuestionNameTheirVolumes() {
        #expect(VolumeActionText.button(.eject, name: "Backup") == "Eject Backup")
        #expect(VolumeActionText.button(.disconnect, name: "Share") == "Disconnect Share")
        #expect(VolumeActionText.button(.mount, name: "Spare") == "Mount Spare")
        #expect(VolumeActionText.question(others: ["Photos"]) == "Also ejects “Photos”, on the same disk.")
        #expect(
            VolumeActionText.question(others: ["Photos", "Music"])
                == "Also ejects “Photos” and “Music”, on the same disk.")
    }

    @Test func aProcessIsNamedByItsApp() {
        let shell = "/usr/bin/tail"
        #expect(DiskUser(executablePath: shell, appName: "Terminal") == .app("Terminal"))
        #expect(DiskUser(executablePath: shell, appName: nil) == .app("tail"))
        let agent = "/Applications/Sync.app/Contents/Helpers/Agent.app/Contents/MacOS/Agent"
        #expect(DiskUser(executablePath: agent, appName: nil) == .app("Sync"))
        #expect(DiskUser(executablePath: nil, appName: nil) == nil)
        // Whichever app opened the image, the image is what has to be ejected.
        let helper = "/System/Library/PrivateFrameworks/DiskImages.framework/Resources/diskimages-helper"
        #expect(DiskUser(executablePath: helper, appName: "Terminal") == .diskImage)
    }
}
