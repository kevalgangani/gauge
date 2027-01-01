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
    /// What the process ends with when it can't open the picture, and when that takes too much memory.
    private static let (unreadable, tooMuchMemory): (Int32, Int32) = (65, 71)
    /// The most memory the process may take, in bytes. A photo of a phone needs less than 20 MB.
    static let mostMemory: UInt64 = 300_000_000

    private let program: URL?
    private let timeout: Duration
    private let queue = PictureQueue()
    /// Those it couldn't make small. They aren't tried again until Gauge restarts.
    private var failed: Set<Name> = []
    /// What it made, also while the panel is closed, as making it again takes long.
    private var made = KeptPictures(most: 60, mostBytes: 40_000_000)
    /// Another number each time something is forgotten.
    private var round = 0

    /// The process is one of `program`. It has `timeout`, and a second more before it is killed.
    init(program: URL? = Bundle.main.executableURL, timeout: Duration = .seconds(9)) {
        (self.program, self.timeout) = (program, timeout)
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
        guard !failed.contains(name), !Task.isCancelled, let data = await read() else { return nil }
        let round = round
        do {
            let answer = try await answer(to: data, wanted)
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

    /// What the process prints; nil when it doesn't end as it should. Throws when the task was cancelled, or when it
    /// couldn't be started.
    private func answer(to data: Data, _ wanted: PictureSize) async throws -> Data? {
        guard let program else { throw CocoaError(.fileNoSuchFile) }
        try Task.checkCancellation()
        let process = Process()
        process.executableURL = program
        process.arguments =
            [Self.argument] + [wanted.room.width, wanted.room.height].map { String(Int($0)) }
            + [wanted.fills ? "fill" : "fit"]
        process.standardError = FileHandle.nullDevice
        process.qualityOfService = .userInitiated
        let helper = try HelperProcess(starting: process, input: data, most: PictureDecoder.mostBytes(wanted))
        let deadline = Task { [timeout] in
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
        guard let wanted = wanted(arguments.dropFirst(2)) else { exit(EX_USAGE) }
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

    /// What the process prints about the picture in `data`; nil when it can't open that.
    static func reply(to data: Data, _ wanted: PictureSize) -> Data? {
        PictureDecoder.source(data).flatMap { PictureDecoder.decode($0.source, wanted) }
            .flatMap(PictureDecoder.answer)
    }
}
