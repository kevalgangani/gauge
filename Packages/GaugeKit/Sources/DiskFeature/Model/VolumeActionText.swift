import Foundation
import SystemKit

/// The words of ejecting, disconnecting and mounting.
enum VolumeActionText {
    /// A button's name for VoiceOver and its tooltip, such as "Eject Backup".
    static func button(_ action: VolumeAction, name: String) -> String {
        switch action {
        case .eject: String(localized: "Eject \(name)", bundle: .module)
        case .disconnect: String(localized: "Disconnect \(name)", bundle: .module)
        case .mount: String(localized: "Mount \(name)", bundle: .module)
        }
    }

    /// Asks before other volumes go too, for example "Also ejects “Photos” and “Music”, on the
    /// same disk."
    static func question(others: [String]) -> String {
        let names = others.map { String(localized: "“\($0)”", bundle: .module) }.formatted(.list(type: .and))
        return String(localized: "Also ejects \(names), on the same disk.", bundle: .module)
    }

    /// Why `action` on the volume `name` failed, and what to do about it.
    ///
    /// - Parameters:
    ///   - busyName: The volume in use, which may be another one on the same disk.
    ///   - user: Who is using it, if known.
    static func failure(
        _ error: VolumeActionError, action: VolumeAction, name: String, busyName: String?, user: DiskUser?
    ) -> String {
        switch error {
        case .inUse where action != .mount:
            return inUse(busyName ?? name, by: user)
        case .locked:
            return String(localized: "“\(name)” is encrypted. Unlock it in Disk Utility first.", bundle: .module)
        case .notPermitted:
            return String(localized: "macOS says you don't have permission to do this.", bundle: .module)
        case .notFound:
            return String(localized: "“\(name)” is no longer connected.", bundle: .module)
        case .inUse, .failed:
            switch action {
            case .eject: return String(localized: "“\(name)” couldn't be ejected.", bundle: .module)
            case .disconnect: return String(localized: "“\(name)” couldn't be disconnected.", bundle: .module)
            case .mount: return String(localized: "“\(name)” couldn't be mounted.", bundle: .module)
            }
        }
    }

    private static func inUse(_ name: String, by user: DiskUser?) -> String {
        switch user {
        case .app(let app):
            String(
                localized: "\(app) is using “\(name)”. Quit the app or close the files on that disk, then try again.",
                bundle: .module)
        case .diskImage:
            String(
                localized: "A disk image stored on “\(name)” is open. Eject it first, then try again.",
                bundle: .module)
        case nil:
            String(localized: "“\(name)” is in use. Close its files, then try again.", bundle: .module)
        }
    }
}
