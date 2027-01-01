import AppKit

/// Decides what goes on the clipboard for the items that are pasted or copied from the history.
enum ClipJoiner {
    /// What the clipboard gets.
    enum Result: Equatable {
        /// These forms, or these files. Neither when nothing is left of the items.
        case one([ClipForm], [URL])
        /// The items can't be on the clipboard together.
        case oneByOne
    }

    /// Neighbors of a mix that are pasted at once.
    struct Run {
        var clips: [Copied]
        /// Whether texts can be added.
        let isText: Bool
        /// How many items of the mix are done once it is pasted.
        var end: Int { (places.last ?? -1) + 1 }
        /// Where its items are in the mix.
        var places: [Int]
    }

    /// Puts `clips` together in their order. One keeps all its forms, files stay files, and everything with a text
    /// becomes one text. `plainText` leaves only text, also of files; a picture has none and stays what it is.
    /// `removesTracking` cleans what is a link, and not a text with links in it. Files that are gone are left out.
    static func join(
        _ clips: [Copied], plainText: Bool, separator: Separator, removesTracking: Bool
    ) -> Result {
        let clips = clips.filter { !isGone($0) }
        guard let first = clips.first else { return .one([], []) }
        if !plainText, clips.allSatisfy({ $0.kind == .files }) { return .one([], clips.flatMap(urls)) }
        if clips.count == 1, !plainText || first.kind == .image {
            return .one(removesTracking && first.kind == .link ? formsWithoutTracking(of: first) : first.forms, [])
        }
        guard canJoin(clips.map(\.kind), plainText: plainText) else { return .oneByOne }
        let texts = clips.flatMap { clip in
            switch clip.kind {
            case .link: [removesTracking ? LinkCleaner.cleaned(clip.text) : clip.text]
            case .files: urls(of: clip).map(\.lastPathComponent)
            case .text, .color, .image: [clip.text]
            }
        }
        let text = Data(texts.joined(separator: separator.text).utf8)
        return .one([ClipForm(type: NSPasteboard.PasteboardType.string.rawValue, data: text)], [])
    }

    /// Whether items of these kinds go on the clipboard together.
    static func canJoin(_ kinds: [ClipKind], plainText: Bool) -> Bool {
        kinds.count < 2 || kinds.allSatisfy { $0 == .files } || kinds.allSatisfy { isText($0, plainText: plainText) }
    }

    /// Splits a mix into what is pasted one after another: neighboring texts together, and all else by itself.
    /// Files that are gone are left out.
    static func runs(of clips: [Copied], plainText: Bool) -> [Run] {
        var runs: [Run] = []
        for (index, clip) in clips.enumerated() where !isGone(clip) {
            let isText = isText(clip.kind, plainText: plainText)
            if isText, let last = runs.last, last.isText {
                runs[runs.count - 1] = Run(clips: last.clips + [clip], isText: true, places: last.places + [index])
            } else {
                runs.append(Run(clips: [clip], isText: isText, places: [index]))
            }
        }
        return runs
    }

    /// Whether it can be joined with other texts.
    private static func isText(_ kind: ClipKind, plainText: Bool) -> Bool {
        switch kind {
        case .text, .link, .color: true
        case .files: plainText
        case .image: false
        }
    }

    // MARK: Files

    private static func isGone(_ clip: Copied) -> Bool { clip.kind == .files && urls(of: clip).isEmpty }

    /// Its files that can still be found, without asking the user for anything or mounting a disk.
    static func urls(of clip: Copied) -> [URL] {
        clip.forms.compactMap { url(of: $0.data) }
    }

    /// The same for the file of one bookmark.
    static func url(of bookmark: Data) -> URL? {
        var isStale = false
        return try? URL(
            resolvingBookmarkData: bookmark, options: [.withoutUI, .withoutMounting], bookmarkDataIsStale: &isStale)
    }

    // MARK: Tracking

    /// The address is cleaned in the forms that are nothing else. RTF and HTML are never edited: they stay as they
    /// are, or are left out when they may track.
    private static func formsWithoutTracking(of link: Copied) -> [ClipForm] {
        link.forms.compactMap { form in
            switch NSPasteboard.PasteboardType(form.type) {
            case .string:
                // It can have space around the address.
                text(of: form) {
                    $0.replacingOccurrences(of: link.text, with: LinkCleaner.cleaned(link.text), options: .literal)
                }
            case .URL: text(of: form, LinkCleaner.cleaned)  // It can be written in another way than the text.
            default: TrackingFinder.mayTrack(form.data) ? nil : form
            }
        }
    }

    private static func text(of form: ClipForm, _ change: (String) -> String) -> ClipForm? {
        String(data: form.data, encoding: .utf8).map { ClipForm(type: form.type, data: Data(change($0).utf8)) }
    }
}

extension Separator {
    /// What it puts between two texts.
    fileprivate var text: String {
        switch self {
        case .newLine: "\n"
        case .space: " "
        case .comma: ", "
        case .nothing: ""
        }
    }
}
