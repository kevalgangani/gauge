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

    /// What starts the process, before the width and height wanted and whether it fills them.
    static let argument = "--make-picture-small"
    /// What comes in place of those when only the size of the picture is wanted.
    private static let sizeOnly = "size"
    /// What the process ends with when it can't open the picture, and when that takes too much memory.
    private static let (unreadable, tooMuchMemory): (Int32, Int32) = (65, 71)
    /// The most memory the process may take, in bytes. A photo of a phone needs less than 20 MB.
    static let mostMemory: UInt64 = 300_000_000

    /// The most bytes that an answer with a size can have.
    private static let mostOfSize = 100

    private let program: URL?
    private let timeout: Duration
    /// How long it may take to find out a size.
    private let sizeTimeout: Duration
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
        sizeTimeout: Duration = .seconds(2)
    ) {
        (self.program, self.timeout, self.sizeTimeout) = (program, timeout, sizeTimeout)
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
    /// ends the process. Of those that wait, the one with the latest `date` is next.
    func picture(
        _ name: Name, _ wanted: PictureSize, date: Date, from read: @escaping @Sendable () async -> Data?
    ) async -> CGImage? {
        await queue.run(date) { await self.make(name, wanted, from: read) }
    }

    private func make(_ name: Name, _ wanted: PictureSize, from read: @Sendable () async -> Data?) async -> CGImage? {
        // Before the picture is read, as its item can be deleted meanwhile.
        let round = round
        guard !failed.contains(name), !Task.isCancelled, let data = await read() else { return nil }
        do {
            let answer = try await answer(to: data, wanted)
            if let picture = answer.flatMap({ PictureDecoder.picture(inAnswer: $0, wanted) }) {
                // What was forgotten meanwhile doesn't come back.
                if round == self.round { made.keep(picture, as: PictureKey(name: name, size: wanted)) }
                return picture
            }
            failed.insert(name)
        } catch {
            // It couldn't be started, or nobody wants it any more: the picture isn't to blame.
        }
        return nil
    }

    private func answer(to data: Data, _ wanted: PictureSize) async throws -> Data? {
        let arguments =
            [wanted.room.width, wanted.room.height].map { String(Int($0)) } + [wanted.fills ? "fill" : "fit"]
        return try await answer(to: data, arguments, within: timeout, most: PictureDecoder.mostBytes(wanted))
    }

    /// The size that the picture `data` is shown in; nil when there is none, or it takes too long to find out. Most
    /// of them need no process. This waits for none of the pictures that are made small.
    @concurrent nonisolated func size(of data: Data) async -> CGSize? {
        let (size, isForeign) = CopiedPicture.size(of: data)
        guard isForeign else { return size }
        let answer = try? await answer(to: data, [Self.sizeOnly], within: sizeTimeout, most: Self.mostOfSize)
        return answer.flatMap { $0 }.flatMap(PictureDecoder.size(inAnswer:))
    }

    /// What the process prints; nil when it doesn't end as it should. Throws when the task was cancelled, or when it
    /// couldn't be started.
    private nonisolated func answer(
        to data: Data, _ arguments: [String], within timeout: Duration, most: Int
    ) async throws -> Data? {
        guard let program else { throw CocoaError(.fileNoSuchFile) }
        try Task.checkCancellation()
        let process = Process()
        process.executableURL = program
        process.arguments = [Self.argument] + arguments
        process.standardError = FileHandle.nullDevice
        process.qualityOfService = .userInitiated
        let helper = try HelperProcess(starting: process, input: data, most: most)
        let deadline = Task {
            // What the Mac sleeps doesn't count.
            try await SuspendingClock().sleep(for: timeout)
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
        let (rest, wanted) = (arguments.dropFirst(2), wanted(arguments.dropFirst(2)))
        guard wanted != nil || rest.elementsEqual([sizeOnly]) else { exit(EX_USAGE) }
        HelperLife.endWithParent()
        // Before the picture is there.
        let watch = MemoryWatch(limit: mostMemory) { _exit(tooMuchMemory) }
        defer { watch.stop() }
        guard let data = try? FileHandle.standardInput.readToEnd(), let answer = reply(to: data, wanted) else {
            exit(unreadable)
        }
        try? FileHandle.standardOutput.write(contentsOf: answer)
        exit(0)
    }

    static func wanted(_ arguments: ArraySlice<String>) -> PictureSize? {
        let sides = arguments.dropLast().compactMap { Int($0) }
        guard arguments.count == 3, sides.count == 2, sides.allSatisfy({ (1...10_000).contains($0) }),
            let way = arguments.last,
            ["fill", "fit"].contains(way)
        else { return nil }
        return PictureSize(room: CGSize(width: sides[0], height: sides[1]), fills: way == "fill")
    }

    /// What the process prints about the picture in `data`, with nil as `wanted` only its size; nil when it can't open
    /// that.
    static func reply(to data: Data, _ wanted: PictureSize?) -> Data? {
        guard let (source, _) = PictureDecoder.source(data) else { return nil }
        guard let wanted else { return PictureDecoder.answer(sizeOf: source) }
        return PictureDecoder.decode(source, wanted).flatMap(PictureDecoder.answer)
    }
}
