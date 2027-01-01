import AppKit

/// Puts items of the history on the clipboard, and presses ⌘V in the app the user is in.
@MainActor
final class Paster {
    /// What became of it.
    enum Outcome: Equatable {
        /// All of it was pasted.
        case pasted
        /// It is on the clipboard, and the user has to paste it.
        case copied
        /// Something came in between. The first `done` items were pasted.
        case stopped(done: Int)
        /// Nothing was done: the items don't go on the clipboard together, nothing is left of them, the clipboard
        /// didn't take them, or something else is being pasted.
        case refused
    }

    /// How long keys the user holds are waited for: a second, in short steps.
    private static let keyWait = (step: Duration.milliseconds(50), steps: 20)
    /// How long after one item the next one of a mix is pasted. The app has to have read the first by then.
    private static let pause: Duration = .milliseconds(300)

    private let mac: Mac
    private let settings: ClipboardSettings
    private let show: (ClipboardNotice) -> Void
    private var isPasting = false

    /// `show` gets what the screen is to say when something couldn't be pasted.
    init(mac: Mac, settings: ClipboardSettings, show: @escaping (ClipboardNotice) -> Void) {
        self.mac = mac
        self.settings = settings
        self.show = show
    }

    /// Whether Gauge may press ⌘V now.
    var canPaste: Bool { settings.pastes && mac.hasAccessibility() && !mac.hasSecureInput() }

    /// Puts `clips` on the clipboard, for the user to paste. Items that don't go there together are refused.
    func copy(_ clips: [Copied], plainText: Bool) -> Outcome {
        guard case .one(let forms, let urls) = join(clips, plainText: plainText),
            write(forms, urls, isSecret: clips.contains(where: \.isSecret)) != nil
        else { return .refused }
        return .copied
    }

    /// Pastes `clips` into `app`, the one that was in front when the user chose them. When that can't be done they
    /// are only copied, and a notice says so. Items that don't go on the clipboard together are pasted one after
    /// another, or not touched.
    func paste(_ clips: [Copied], plainText: Bool, into app: pid_t?) async -> Outcome {
        guard !isPasting else { return .refused }
        isPasting = true
        defer { isPasting = false }
        switch join(clips, plainText: plainText) {
        case .one(let forms, let urls):
            guard let count = write(forms, urls, isSecret: clips.contains(where: \.isSecret)) else { return .refused }
            return await pressPaste(count, into: app)
        case .oneByOne:
            return await pasteEach(clips, plainText: plainText, into: app)
        }
    }

    private func join(_ clips: [Copied], plainText: Bool) -> ClipJoiner.Result {
        ClipJoiner.join(
            clips, plainText: plainText || settings.plainText, separator: settings.separator,
            removesTracking: settings.removesTracking)
    }

    /// Writes this with the marks it needs, and returns the change count of it; nil when there is nothing to write
    /// or it wasn't taken.
    private func write(_ forms: [ClipForm], _ urls: [URL], isSecret: Bool) -> Int? {
        guard !forms.isEmpty || !urls.isEmpty else { return nil }
        var marks = [ClipReader.ownType.rawValue]
        // Other apps that keep what is copied leave it alone then.
        if isSecret { marks.append(IgnoreRules.concealedType) }
        return mac.write(forms + marks.map { ClipForm(type: $0, data: Data()) }, urls)
    }

    // MARK: Pressing ⌘V

    /// Pastes what was just written, with this change count.
    private func pressPaste(_ count: Int, into app: pid_t?) async -> Outcome {
        if canPaste(into: app) {
            let areReleased = await keysAreReleased()
            guard mac.changeCount() == count else { return .stopped(done: 0) }
            if areReleased, canPaste(into: app), mac.pressPaste() { return .pasted }
        }
        show(.copied)
        return .copied
    }

    private func pasteEach(_ clips: [Copied], plainText: Bool, into app: pid_t?) async -> Outcome {
        guard canPaste(into: app) else {
            if !mac.hasAccessibility() { show(.needsAccessibility) }
            return .refused
        }
        var last: Int?
        for (done, clip) in clips.enumerated() {
            // Files that are gone are left out.
            guard case .one(let forms, let urls) = join([clip], plainText: plainText),
                !forms.isEmpty || !urls.isEmpty
            else { continue }
            if last != nil { await mac.sleep(Self.pause) }
            // All of it is asked before writing, so what the user copied meanwhile isn't lost.
            guard await keysAreReleased(), canPaste(into: app), last == nil || mac.changeCount() == last,
                let count = write(forms, urls, isSecret: clip.isSecret)
            else { return last == nil ? .refused : .stopped(done: done) }
            last = count
            guard canPaste(into: app), mac.changeCount() == count, mac.pressPaste() else {
                return .stopped(done: done)
            }
        }
        return last == nil ? .refused : .pasted
    }

    /// Whether ⌘V would reach `app`, and not Gauge or an app the user has gone to since.
    private func canPaste(into app: pid_t?) -> Bool {
        guard let app, app != getpid(), !Task.isCancelled else { return false }
        return canPaste && mac.frontPID() == app
    }

    /// Waits until the user holds no modifier key: with one more, ⌘V does something else. False when that takes
    /// too long.
    private func keysAreReleased() async -> Bool {
        for _ in 0..<Self.keyWait.steps {
            if !mac.modifiersAreDown() { return true }
            await mac.sleep(Self.keyWait.step)
        }
        return !mac.modifiersAreDown()
    }
}
