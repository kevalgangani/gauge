import Foundation
import UniformTypeIdentifiers

/// A copied file as Quick Look shows it: as the system previews it, or with its icon only.
///
/// Nobody agreed to anything being fetched for a look. So what the preview could load from the network isn't previewed,
/// nor is a file that isn't on this Mac. Cards of contacts aren't either: macOS makes their preview within Gauge, which
/// would then ask for the contacts.
struct QuickLookFile: Equatable, Sendable {
    let url: URL
    let type: UTType
    /// In bytes; nil for a folder, which would have to be searched.
    let size: Int?
    let isPreviewed: Bool

    /// What can show something from the network, with all that conforms to it.
    private static let online: [UTType] =
        [.html, .webArchive, .svg, .emailMessage, .internetLocation, .playlist, .m3uPlaylist]
        + [
            "com.apple.web-internet-location", "com.microsoft.internet-shortcut", "public.xhtml",
            "com.apple.mail.email",
            "com.apple.mail.emlx", "org.ietf.mhtml",
        ].compactMap { UTType($0) }

    /// The same for a file whose type no app on this Mac knows.
    private static let onlineEndings: Set = [
        "webloc", "url", "inetloc", "html", "htm", "shtml", "xht", "xhtml", "webarchive", "svg", "svgz", "eml", "emlx",
        "mht", "mhtml", "m3u", "m3u8", "pls",
    ]

    /// Asks the disk about `url`, which can take its time, but reads nothing of what is in the file.
    init(_ url: URL) {
        self.url = url
        // The preview follows a link.
        let target = url.resolvingSymlinksInPath()
        let values = try? target.resourceValues(forKeys: [
            .contentTypeKey, .fileSizeKey, .isDirectoryKey, .isAliasFileKey, .volumeIsLocalKey,
            .ubiquitousItemDownloadingStatusKey,
        ])
        let isFolder = values?.isDirectory != false
        type = values?.contentType ?? UTType(filenameExtension: target.pathExtension) ?? .data
        size = isFolder ? nil : values?.fileSize
        var status = stat()
        let isHere =
            lstat(target.path, &status) == 0
            && Self.isHere(
                isLocal: values?.volumeIsLocal == true, flags: status.st_flags,
                download: values?.ubiquitousItemDownloadingStatus)
        // An alias can lead to another Mac.
        isPreviewed =
            !isFolder && values?.isAliasFile != true && Self.canPreview(type, isHere: isHere)
            && Self.onlineEndings.isDisjoint(with: [url, target].map { $0.pathExtension.lowercased() })
    }

    static func canPreview(_ type: UTType, isHere: Bool) -> Bool {
        isHere && !type.conforms(to: .directory) && !type.conforms(to: .contact)
            && !online.contains { type.conforms(to: $0) }
    }

    /// Whether all of a file is on this Mac. `flags`: as `stat` gives them. `download`: what iCloud Drive says; nil for
    /// a file that isn't there.
    static func isHere(isLocal: Bool, flags: UInt32, download: URLUbiquitousItemDownloadingStatus?) -> Bool {
        // Other clouds too mark like this what they only have online.
        isLocal && flags & UInt32(SF_DATALESS) == 0 && download != .notDownloaded
    }
}
