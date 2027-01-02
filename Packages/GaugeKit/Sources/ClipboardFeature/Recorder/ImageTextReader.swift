import Foundation
import GaugeCore
import Observation

/// Finds the text in the pictures of the history, so the search finds them by it. It reads one at a time, the newest
/// first, and nothing while the Mac saves power.
@MainActor
final class ImageTextReader {
    /// The pictures of one round at which the process ended without an answer.
    private struct Round {
        /// They are for the next round.
        var passedOver: Set<Int64> = []
        /// The last one, until the next picture tells whether it was at fault.
        var unanswered: Int64?
    }

    /// What ``read`` gave, or what is known of a picture without it.
    private struct Answer {
        let text: String?
        var isFromProcess = true

        /// There is no picture to read.
        static let noPicture = Answer(text: "", isFromProcess: false)
    }

    /// How often the process may end without an answer at one picture. Then that counts as one without text.
    private static let tries = 3

    /// Where a picture is while it is read: in the user's own temporary folder, in one of this app's.
    nonisolated static let standardFolder = standardFolder(bundleID: Log.subsystem)

    nonisolated static func standardFolder(bundleID: String) -> URL {
        FileManager.default.temporaryDirectory
            .appending(path: "\(bundleID).clipboard-images", directoryHint: .isDirectory)
    }

    private let store: ClipStore
    private let settings: ClipboardSettings
    private let read: @Sendable (URL) async throws -> String?
    private let readNow: @Sendable (URL) async throws -> String?
    private let isLowPower: () -> Bool
    private let folder: URL
    private let center: NotificationCenter
    private var observer: (any NSObjectProtocol)?

    /// Whether the user paused the saving. What is being read is finished, and nothing new begins.
    var isPaused = false {
        didSet { if isPaused != oldValue { apply() } }
    }
    private var hasStarted = false
    /// Whether Gauge quits, and nothing new begins.
    private var isEnding = false
    /// What the setting was when the tool was last seen on. At first as if it was on: the texts may still be there.
    private var readsImages = true
    /// The settings it was last told of, by ``apply()``.
    private var known: [Bool] = []
    /// Whether the texts are to be deleted. Until that is done, none is added.
    private var owesDeletion = false
    /// Whether there may be something to do that ``work`` hasn't seen.
    private var hasNews = false
    /// Does one thing after the other, until there is nothing left. It is never cancelled, only ``reading`` is.
    private var work: Task<Void, Never>?
    /// Reads the one picture.
    private var reading: Task<Answer, any Error>?
    /// How often the process ended without an answer, by picture.
    private var failures: [Int64: Int] = [:]
    /// Reads those that the user asked for, by picture.
    private var asked: [Int64: Task<String?, Never>] = [:]

    /// `read` gives the text in the picture at a URL, which is empty when there is none, and nil when it began and got
    /// no answer. It throws when it couldn't begin, and ends early when its task is cancelled.
    /// `readNow` does the same while the user waits for it, and is the same if none is given.
    /// `folder` is this reader's own: whatever is in it at the start is deleted.
    init(
        store: ClipStore, settings: ClipboardSettings, read: @escaping @Sendable (URL) async throws -> String?,
        readNow: (@Sendable (URL) async throws -> String?)? = nil, isLowPower: @escaping () -> Bool,
        folder: URL = ImageTextReader.standardFolder,
        center: NotificationCenter = .default
    ) {
        self.store = store
        self.settings = settings
        self.read = read
        self.readNow = readNow ?? read
        self.isLowPower = isLowPower
        self.folder = folder
        self.center = center
    }

    // MARK: Starting and stopping

    /// Whether a picture may be read on.
    private var mayGoOn: Bool {
        settings.isEnabled && settings.readsImages && !owesDeletion && !isEnding && !isLowPower()
    }

    private var wanted: [Bool] { [settings.isEnabled, settings.readsImages] }

    /// Starts or stops to match the settings and the Mac. It follows both by itself from the first time on.
    func apply() {
        guard !isEnding else { return }
        if !hasStarted { start() }
        known = wanted
        if settings.isEnabled, settings.readsImages != readsImages {
            readsImages = settings.readsImages
            if !readsImages { owesDeletion = true }
        }
        if !mayGoOn { reading?.cancel() }
        guard owesDeletion || mayGoOn else { return }
        hasNews = true
        if work == nil { work = Task { await doAll() } }
    }

    /// Reads what there is to read, and returns when that is done.
    func wake() async {
        apply()
        await work?.value
    }

    /// Ends the reading. For when Gauge quits.
    func flush() async {
        isEnding = true
        reading?.cancel()
        for task in asked.values { task.cancel() }
        observer.map(center.removeObserver)
        observer = nil
        await work?.value
        for task in asked.values { _ = await task.value }
    }

    /// The text in the picture `id` that the user asks for, also while the Mac saves power or texts aren't kept. Nil
    /// when it couldn't be read. It doesn't wait for the one that is being read. Whoever asks for the same picture
    /// meanwhile gets the same text.
    func readNow(_ id: Int64) async -> String? {
        guard !isEnding else { return nil }
        if let task = asked[id] { return await task.value }
        let task = Task { await text(of: id) }
        asked[id] = task
        defer { asked[id] = nil }
        return await task.value
    }

    private func text(of id: Int64) async -> String? {
        do {
            try await store.open()
            let text = try await Self.text(of: id, in: store, folder, readNow).text
            guard let text, !Task.isCancelled else { return nil }
            await keep(text, of: id)
            return text
        } catch {
            log(error)
            return nil
        }
    }

    /// Saves `text`, so the picture `id` needn't be read again, if texts are kept. It is of use without that too, as on
    /// a full disk.
    private func keep(_ text: String, of id: Int64) async {
        guard settings.isEnabled, settings.readsImages, !owesDeletion else { return }
        do { try await store.setImageText(text, id) } catch { return log(error) }
        guard !settings.readsImages else { return }
        // That was turned off meanwhile, and the texts may have been deleted before this one came.
        owesDeletion = true
        apply()
    }

    private func start() {
        hasStarted = true
        // Gauge may have crashed while it read one.
        try? FileManager.default.removeItem(at: folder)
        observer = center.addObserver(
            forName: .NSProcessInfoPowerStateDidChange, object: nil, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.apply() } }
        followSettings()
    }

    private func followSettings() {
        withObservationTracking {
            _ = wanted
        } onChange: { [weak self] in
            // It is called before the change.
            Task { @MainActor in
                guard let self else { return }
                self.followSettings()
                // Whoever changed them may have said so already. Twice would be two tries for a picture.
                if self.wanted != self.known { self.apply() }
            }
        }
    }

    // MARK: Working

    private func doAll() async {
        while hasNews, !isEnding {
            hasNews = false
            // After the last reading ended, so nothing comes later.
            if owesDeletion { await deleteTexts() }
            var round = Round()
            while mayGoOn, !isPaused, await readNext(in: &round) {}
        }
        work = nil
    }

    private func deleteTexts() async {
        do {
            try await store.open()
            try await store.deleteImageTexts()
            owesDeletion = false
        } catch {
            log(error)
        }
    }

    /// Reads the newest picture that nobody looked at, and saves its text. False when there is none, or when something
    /// went wrong that has nothing to do with the picture: that is for the next time.
    private func readNext(in round: inout Round) async -> Bool {
        do {
            try await store.open()
            let ids = try await store.imagesWithoutText(limit: round.passedOver.count + 1)
            guard mayGoOn, !isPaused else { return false }
            guard let id = ids.first(where: { !round.passedOver.contains($0) }) else {
                try await countFailure(in: &round)
                return false
            }
            let task = Task { [store, read, folder] in try await Self.text(of: id, in: store, folder, read) }
            reading = task
            let result = await task.result
            reading = nil
            // Whatever it gave, nobody looked at the whole picture. Whoever lets it go on has called ``apply()``.
            if task.isCancelled { return false }
            let answer = try result.get()
            guard let text = answer.text else {
                ClipFiles.logger.notice("Nobody could look for text in a picture")
                // Two in a row: it is the Mac, and neither counts.
                guard round.unanswered == nil else { return false }
                round.unanswered = id
                round.passedOver.insert(id)
                return true
            }
            try await store.setImageText(text, id)
            failures[id] = nil
            if answer.isFromProcess { try await countFailure(in: &round) }
            return true
        } catch {
            log(error)
            return false
        }
    }

    /// Counts the last failure of `round`, if there is one. After the third at a picture nobody looks at it again.
    private func countFailure(in round: inout Round) async throws {
        guard let id = round.unanswered else { return }
        round.unanswered = nil
        failures[id, default: 0] += 1
        guard failures[id, default: 0] >= Self.tries else { return }
        try await store.setImageText("", id)
        failures[id] = nil
    }

    /// The text in the picture `id`: empty when there is none or it can't be opened, and nil when nobody could look.
    private nonisolated static func text(
        of id: Int64, in store: ClipStore, _ folder: URL, _ read: @Sendable (URL) async throws -> String?
    ) async throws -> Answer {
        // It may have been deleted meanwhile. One without a size may be a good one, of which nobody could tell it.
        guard let picture = try await store.picture(id), PictureDecoder.source(picture) != nil else {
            return .noPicture
        }
        let file = folder.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        try FileManager.default.createDirectory(
            at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        guard
            FileManager.default.createFile(
                atPath: file.path, contents: picture, attributes: [.posixPermissions: 0o600])
        else { throw CocoaError(.fileWriteUnknown) }
        try Task.checkCancellation()
        return Answer(text: try await read(file))
    }

    /// Without the text of the error: it can have a path in it.
    private func log(_ error: any Error) {
        let error = error as NSError
        ClipFiles.logger.error(
            "Couldn't look for text in pictures: \(error.domain, privacy: .public) \(error.code, privacy: .public)")
    }
}
