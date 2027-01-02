import Foundation
import ImageIO
import SystemKit

/// Makes the pictures small that Gauge doesn't open itself, in a process of its own that ends when it takes too much
/// memory or time. One at a time. The process is Gauge's own program, started with an argument.
actor PictureHelper {
    /// What a picture is known by.
    struct Name: Hashable {
        let id: Int64
        /// Nil for what was copied itself.
        let file: URL?
    }

    /// What starts the process, before the ``PictureQuestion``.
    static let argument = "--make-picture-small"
    /// What the process ends with when it can't open the picture, and when that takes too much memory.
    private static let (unreadable, tooMuchMemory): (Int32, Int32) = (65, 71)
    /// The most memory the process may take, in bytes. A photo of a phone needs less than 20 MB.
    static let mostMemory: UInt64 = 300_000_000

    private let program: URL?
    private let timeout: Duration
    /// How long it may take to find out a size.
    private let sizeTimeout: Duration
    /// Lets so much time go by. Tests have their own.
    private let wait: @Sendable (Duration) async throws -> Void
    private let queue = PictureQueue()
    /// Those it couldn't make small. They aren't tried again until Gauge restarts.
    private var failed: Set<Name> = []
    /// What it made, also while the panel is closed, as making it again takes long.
    private var made = KeptPictures(most: 60, mostBytes: 40_000_000)
    /// Another number each time something is forgotten.
    private var round = 0

    /// The process is one of `program`. It has `timeout`, or `sizeTimeout` when only a size is wanted, and a second
    /// more before it is killed.
    init(
        program: URL? = Bundle.main.executableURL, timeout: Duration = .seconds(9),
        sizeTimeout: Duration = .seconds(2),
        // What the Mac sleeps doesn't count.
        wait: @escaping @Sendable (Duration) async throws -> Void = { try await SuspendingClock().sleep(for: $0) }
    ) {
        (self.program, self.timeout, self.sizeTimeout, self.wait) = (program, timeout, sizeTimeout, wait)
    }

    func hasFailed(_ name: Name) -> Bool { failed.contains(name) }

    /// How many pictures are kept now.
    var count: Int { made.count }

    /// The picture, if it was made before.
    func kept(_ key: PictureKey) -> CGImage? { made.picture(key) }

    /// Forgets the pictures of what isn't in `store` any more.
    func forgetDeleted(in store: ClipStore) async {
        round += 1
        guard made.count > 0 else { return }
        let clips = (try? await store.clips(Array(made.ids))) ?? []
        let files = Dictionary(
            uniqueKeysWithValues: clips.map { ($0.id, [$0.preview?.imageFile, $0.preview?.iconFile]) })
        made.drop { key in
            guard let files = files[key.name.id] else { return true }
            return key.name.file.map { !files.contains($0.lastPathComponent) } ?? false
        }
    }

    func forgetAll() {
        round += 1
        made.drop { _ in true }
    }

    /// The small picture of what `read` gives; nil when that fails, failed before, or the task was cancelled, which
    /// ends the process. Of those that wait, the one with the latest `date` is next. It is kept here only if `isKept`.
    func picture(
        _ name: Name, _ wanted: PictureSize, date: Date, isKept: Bool = true,
        from read: @escaping @Sendable () async -> Data?
    ) async -> CGImage? {
        await queue.run(date) { await self.make(name, wanted, isKept: isKept, from: read) }
    }

    private func make(
        _ name: Name, _ wanted: PictureSize, isKept: Bool, from read: @Sendable () async -> Data?
    ) async -> CGImage? {
        // Before the picture is read, as its item can be deleted meanwhile.
        let round = round
        guard !failed.contains(name), !Task.isCancelled, let data = await read() else { return nil }
        do {
            let answer = try await answer(to: data, .picture(wanted), within: timeout)
            if let picture = answer.flatMap({ PictureDecoder.picture(inAnswer: $0, wanted) }) {
                // What was forgotten meanwhile doesn't come back.
                if isKept, round == self.round { made.keep(picture, as: PictureKey(name: name, size: wanted)) }
                return picture
            }
            failed.insert(name)
        } catch {
            // It couldn't be started, or nobody wants it any more: the picture isn't to blame.
        }
        return nil
    }

    /// The size that the picture `data` is shown in; nil when there is none, or it takes too long to find out. Most
    /// of them need no process. This waits for none of the pictures that are made small.
    @concurrent nonisolated func size(of data: Data) async -> CGSize? {
        let (size, isForeign) = CopiedPicture.size(of: data)
        guard isForeign else { return size }
        let answer = try? await answer(to: data, .size, within: sizeTimeout)
        return answer.flatMap { $0 }.flatMap(PictureDecoder.size(inAnswer:))
    }

    /// `data`, which a web page sent, as the preview of a link, `width` pixels wide at most; nil when it is no picture,
    /// or one that is too large. What ``PictureFile`` can clean needs no process. This waits for no other picture.
    @concurrent nonisolated func preview(of data: Data, width: Int) async -> Data? {
        if let cleaned = PictureFile.cleaned(data) { return PreviewPictures.small(cleaned: cleaned, width: width) }
        guard PreviewPictures.isForHelper(data) else { return nil }
        let answer = try? await answer(to: data, .preview(width: width), within: timeout)
        return answer.flatMap { $0 }.flatMap { PreviewPictures.checked($0, width: width) }
    }

    /// What the process prints; nil when it doesn't end as it should. Throws when the task was cancelled, or when it
    /// couldn't be started.
    private nonisolated func answer(
        to data: Data, _ question: PictureQuestion, within timeout: Duration
    ) async throws -> Data? {
        guard let program else { throw CocoaError(.fileNoSuchFile) }
        try Task.checkCancellation()
        let process = Process()
        process.executableURL = program
        process.arguments = [Self.argument] + question.arguments
        process.standardError = FileHandle.nullDevice
        process.qualityOfService = .userInitiated
        let helper = try HelperProcess(starting: process, input: data, most: question.mostBytes)
        let deadline = Task {
            try await wait(timeout)
            helper.stop()
        }
        defer { deadline.cancel() }
        // Cancelled before this, it is stopped at once.
        return try await withTaskCancellationHandler {
            let answer = await helper.answer()
            let status = await helper.end()
            try Task.checkCancellation()
            return status == HelperProcess.Status(reason: .exit, code: 0) ? answer : nil
        } onCancel: {
            helper.stop()
        }
    }

    // MARK: In the process

    /// In the process that is to make a picture small: does so and ends it, also when it can't. Otherwise does nothing.
    static func runIfAsked(_ arguments: [String] = CommandLine.arguments) {
        guard arguments.dropFirst().first == argument else { return }
        // Going on would start a second Gauge.
        guard let question = PictureQuestion(Array(arguments.dropFirst(2))) else { exit(EX_USAGE) }
        HelperLife.endWithParent()
        // Before the picture is there.
        let watch = MemoryWatch(limit: mostMemory) { _exit(tooMuchMemory) }
        defer { watch.stop() }
        guard let data = try? FileHandle.standardInput.readToEnd(), let answer = question.answer(to: data) else {
            exit(unreadable)
        }
        try? FileHandle.standardOutput.write(contentsOf: answer)
        exit(0)
    }
}
