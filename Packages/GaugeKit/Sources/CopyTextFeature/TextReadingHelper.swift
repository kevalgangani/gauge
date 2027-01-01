import CoreText
import Foundation
import ImageIO
import Vision

/// Reads the text in a picture, in a process of its own: macOS's text recognition takes about 200 MB, which
/// are gone with the process. The process is Gauge's own program, started with an argument.
public enum TextReadingHelper {
    /// What a text is read for, as the argument that starts the process.
    enum Purpose: String {
        /// The user waits for it, so a poorer reading is better than none.
        case copying = "--read-text"
        /// It is kept for a search. Only the better model reads, and a picture is made smaller if it is huge.
        case searching = "--read-text-to-search"
    }
    /// What the process ends with when the picture is there and isn't one that macOS can open.
    static let unreadable: Int32 = 65
    /// In place of a picture, before the number of a word: reads a picture of that word. macOS prepares a
    /// model at an app's first reading with it, which takes up to a minute, and keeps it.
    private static let sample = "sample:"
    /// A word for each model macOS has. The one for Latin letters also reads Chinese, Japanese, Korean,
    /// Cyrillic and Thai; Hindi and Arabic have their own.
    private static let sampleWords = [
        // not a text: only macOS reads them.
        "Gauge", "नमस्ते", "مرحبا",
    ]
    /// How long it may take, also the first time.
    static let timeout: Duration = .seconds(120)
    /// The same while nobody waits for it: with a low priority everything takes several times as long.
    private static let patientTimeout: Duration = .seconds(900)
    /// The most pixels that are read for a search. No display has more, and each takes four bytes.
    static let largest = 40_000_000

    /// There is no program to start.
    struct NoProgram: Error {}

    /// The process was started and found nothing out.
    struct Failure: Error {
        /// Whether it said that the picture is at fault. Otherwise it was ended, or something else went wrong.
        var isPictureUnreadable = false
    }

    /// In the process that is to read a text: does so and ends it. Otherwise does nothing. Call it before
    /// anything else of the app starts.
    public static func runIfAsked() {
        let arguments = CommandLine.arguments
        guard (3...4).contains(arguments.count), let purpose = Purpose(rawValue: arguments[1]) else { return }
        // After a crash of Gauge nobody else would end it. Then launchd is the parent, which is number 1.
        let parent = getppid()
        guard parent != 1 else { exit(1) }
        whenGone(parent) { _exit(1) }
        let scripts = arguments.dropFirst(3).first?.split(separator: ",").compactMap {
            MixedScript(rawValue: String($0))
        }
        let (found, status) = reply(to: arguments[2], scripts ?? [], for: purpose)
        if let found { FileHandle.standardOutput.write(found) }
        exit(status)
    }

    /// What the process prints about `picture`, and what it ends with.
    static func reply(
        to picture: String, _ scripts: [MixedScript], for purpose: Purpose
    ) -> (found: Data?, status: Int32) {
        let image = sampleWord(picture).map(sampleImage) ?? self.picture(URL(filePath: picture), for: purpose)
        guard let image else {
            return (nil, FileManager.default.isReadableFile(atPath: picture) ? unreadable : 1)
        }
        guard let found = try? read(image, scripts, for: purpose), let data = try? JSONEncoder().encode(found) else {
            return (nil, 1)
        }
        return (data, 0)
    }

    /// Runs `action` once `process` has ended, also if it had before. It may run twice.
    static func whenGone(_ process: pid_t, _ action: @escaping @Sendable () -> Void) {
        let source = DispatchSource.makeProcessSource(
            identifier: process, eventMask: .exit, queue: .global(qos: .userInitiated))
        // It keeps itself until then.
        source.setEventHandler {
            source.cancel()
            action()
        }
        source.activate()
        if kill(process, 0) != 0, errno == ESRCH { action() }
    }

    /// What is in the picture `file`, also words in `scripts` among English ones, found by a process that ends with
    /// that.
    static func readInOwnProcess(_ file: URL, _ scripts: [MixedScript]) async throws -> ReadText {
        try await run(on: file.path, scripts)
    }

    /// The text in the picture `file`, line by line, for a search. It is empty when there is none or the picture can't
    /// be opened, and nil when the process that was to look ended without an answer, as after too long a time. Throws
    /// when that couldn't be started, or the task was cancelled.
    ///
    /// The process is one of `program`, has this `priority`, and ends with the reading or with the task. What a code in
    /// the picture says is left out: that can be a key.
    public static func text(
        in file: URL, priority: QualityOfService, program: URL? = Bundle.main.executableURL
    ) async throws -> String? {
        try await text(in: file) {
            // What the Mac sleeps doesn't count.
            try await run(
                program, on: $0, for: .searching, priority: priority, timeout: patientTimeout, clock: SuspendingClock())
        }
    }

    static func text(in file: URL, with read: (String) async throws -> ReadText) async throws -> String? {
        do {
            var found = try await read(file.path)
            found.codes = []
            return found.clipboardText(joinsLines: false) ?? ""
        } catch let failure as Failure {
            return failure.isPictureUnreadable ? "" : nil
        }
    }

    /// Has macOS prepare its models, so the first text is read as fast as any other.
    @MainActor static func prepare(
        _ scripts: [MixedScript],
        with read: @MainActor (String, [MixedScript]) async throws -> Void = { _ = try await run(on: $0, $1) }
    ) async {
        // One after the other, each with the whole time: together they would need several times the memory.
        for number in sampleWords.indices { try? await read(sample + String(number), []) }
        for script in scripts { try? await read(sample + "0", [script]) }
    }

    /// The word whose picture is to be read in place of `picture`; nil when that is a file.
    static func sampleWord(_ picture: String) -> String? {
        guard picture.hasPrefix(sample), let number = Int(picture.dropFirst(sample.count)) else { return nil }
        return sampleWords.indices.contains(number) ? sampleWords[number] : nil
    }

    /// What is in `picture`, found by a process of `program`. Cancelling the task ends the process.
    static func run(
        _ program: URL? = Bundle.main.executableURL, on picture: String, _ scripts: [MixedScript] = [],
        for purpose: Purpose = .copying, priority: QualityOfService = .userInitiated, timeout: Duration = timeout,
        clock: any Clock<Duration> = ContinuousClock()
    ) async throws -> ReadText {
        guard let program else { throw NoProgram() }
        try Task.checkCancellation()
        let process = Process()
        process.executableURL = program
        process.arguments = [purpose.rawValue, picture, scripts.map(\.rawValue).joined(separator: ",")]
        process.standardError = FileHandle.nullDevice
        process.qualityOfService = priority
        let output = Pipe()
        process.standardOutput = output
        try process.run()
        let deadline = Task {
            try await clock.sleep(for: timeout)
            process.terminate()
        }
        defer { deadline.cancel() }
        let data = await withTaskCancellationHandler {
            await end(of: output)
        } onCancel: {
            process.terminate()
        }
        try Task.checkCancellation()
        if let found = try? JSONDecoder().decode(ReadText.self, from: data) { return found }
        await end(of: process)
        throw Failure(
            isPictureUnreadable: process.terminationReason == .exit && process.terminationStatus == unreadable)
    }

    private static func end(of process: Process) async {
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                process.waitUntilExit()
                continuation.resume()
            }
        }
    }

    /// All that comes from `output` until it ends. That can take minutes, which no thread of Swift's own few may wait.
    private static func end(of output: Pipe) async -> Data {
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                continuation.resume(returning: output.fileHandleForReading.readDataToEndOfFile())
            }
        }
    }

    /// The picture in `file`. For a search it is turned upright, and made smaller if it has more than ``largest``
    /// pixels.
    static func picture(_ file: URL, for purpose: Purpose) -> CGImage? {
        guard let source = CGImageSourceCreateWithURL(file as CFURL, nil) else { return nil }
        guard purpose == .searching else { return CGImageSourceCreateImageAtIndex(source, 0, nil) }
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let width = properties?[kCGImagePropertyPixelWidth] as? Double ?? 0
        let height = properties?[kCGImagePropertyPixelHeight] as? Double ?? 0
        let isUpright = properties?[kCGImagePropertyOrientation] as? Int ?? 1 == 1
        let scale = min((Double(largest) / max(width * height, 1)).squareRoot(), 1)
        guard scale < 1 || !isUpright else { return CGImageSourceCreateImageAtIndex(source, 0, nil) }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: Int(max(width, height) * scale),
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func sampleImage(of word: String) -> CGImage? {
        guard
            let context = CGContext(
                data: nil, width: 400, height: 120, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 400, height: 120))
        context.textPosition = CGPoint(x: 30, y: 40)
        let font = CTFontCreateUIFontForLanguage(.system, 60, nil)
        let text = CFAttributedStringCreate(nil, word as CFString, [kCTFontAttributeName: font] as CFDictionary)
        if let text { CTLineDraw(CTLineCreateWithAttributedString(text), context) }
        return context.makeImage()
    }

    static func read(
        _ image: CGImage, _ scripts: [MixedScript], for purpose: Purpose = .copying,
        with lines: (CGImage, VNRequestTextRecognitionLevel, [MixedScript]) throws -> [ReadText.Line] = lines(in:_:_:)
    ) throws -> ReadText {
        var found = ReadText()
        do {
            found.lines = try lines(image, .accurate, scripts)
        } catch {
            guard purpose == .copying else { throw error }
            // The quick way knows fewer letters, but works where macOS's better model doesn't load.
            found.lines = try lines(image, .fast, [])
        }
        if purpose == .copying, found.lines.isEmpty { found.codes = (try? codes(in: image)) ?? [] }
        return found
    }

    private static func lines(
        in image: CGImage, _ level: VNRequestTextRecognitionLevel, _ scripts: [MixedScript]
    ) throws -> [ReadText.Line] {
        let size = CGSize(width: image.width, height: image.height)
        return try PicturePieces.pieces(of: image).flatMap { piece in
            let parts = try PicturePieces.parts(of: image, piece).map { part in
                // Each part's memory goes before the next one's comes.
                try autoreleasepool {
                    try lines(inPart: part.image, level, scripts).map { line in
                        ReadText.Line(text: line.text, frame: PicturePieces.frame(line.frame, in: part.rect, of: size))
                    }
                }
            }
            return ReadText.joined(parts)
        }
    }

    private static func lines(
        inPart image: CGImage, _ level: VNRequestTextRecognitionLevel, _ scripts: [MixedScript]
    ) throws -> [ReadText.Line] {
        let larger = try PicturePieces.enlarged(image).map { try lines(inMixed: $0, level, scripts) } ?? []
        // Now and then it finds nothing in a line that it reads in its own size.
        return larger.isEmpty ? try lines(inMixed: image, level, scripts) : larger
    }

    private static func lines(
        inMixed image: CGImage, _ level: VNRequestTextRecognitionLevel, _ scripts: [MixedScript]
    ) throws -> [ReadText.Line] {
        // No language is named: that would keep it from finding others.
        let found = try results(of: image, level, languages: []).map(\.line)
        let readings = scripts.flatMap { script in
            // The memory of one reading goes before the next one's comes.
            autoreleasepool {
                ((try? results(of: image, level, languages: script.languages + ["en-US"])) ?? [])
                    .filter { $0.confidence >= script.minimumConfidence && script.isIn($0.line.text) }
                    .map { MixedLines.Reading(script: script, line: $0.line, confidence: $0.confidence) }
            }
        }
        guard !readings.isEmpty else { return found }
        let english = (try? results(of: image, level, languages: ["en-US"])) ?? []
        return MixedLines.corrected(
            found, readings: readings, english: english.filter { $0.confidence >= 0.5 }.map(\.line))
    }

    /// The lines in `image` read as text in `languages`, or in those macOS finds if none are given, and how sure it
    /// is of each.
    private static func results(
        of image: CGImage, _ level: VNRequestTextRecognitionLevel, languages: [String]
    ) throws -> [(line: ReadText.Line, confidence: Float)] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = level
        request.automaticallyDetectsLanguage = languages.isEmpty
        if !languages.isEmpty { request.recognitionLanguages = languages }
        request.usesLanguageCorrection = true
        try VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap { line in
            line.topCandidates(1).first.map {
                (ReadText.Line(text: $0.string, frame: line.boundingBox), $0.confidence)
            }
        }
    }

    private static func codes(in image: CGImage) throws -> [String] {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr, .microQR, .aztec, .dataMatrix]
        try VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap(\.payloadStringValue)
    }
}
