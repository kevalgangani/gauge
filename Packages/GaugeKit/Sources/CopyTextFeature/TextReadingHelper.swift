import CoreText
import Foundation
import ImageIO
import Vision

/// Reads the text in a picture, in a process of its own: macOS's text recognition takes about 200 MB, which
/// are gone with the process. The process is Gauge's own program, started with an argument.
public enum TextReadingHelper {
    static let argument = "--read-text"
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

    struct Failure: Error {}

    /// In the process that is to read a text: does so and ends it. Otherwise does nothing. Call it before
    /// anything else of the app starts.
    public static func runIfAsked() {
        let arguments = CommandLine.arguments
        guard arguments.count == 3, arguments[1] == argument else { return }
        let image = sampleWord(arguments[2]).map(sampleImage) ?? picture(URL(filePath: arguments[2]))
        guard let image, let found = try? read(image), let data = try? JSONEncoder().encode(found) else {
            exit(1)
        }
        FileHandle.standardOutput.write(data)
        exit(0)
    }

    /// What is in the picture `file`, found by a process that ends with that.
    static func readInOwnProcess(_ file: URL) async throws -> ReadText { try await run(on: file.path) }

    /// Has macOS prepare its models, so the first text is read as fast as any other.
    @MainActor static func prepare(
        with read: @MainActor (String) async throws -> Void = { _ = try await run(on: $0) }
    ) async {
        // One after the other, each with the whole time: together they would need several times the memory.
        for number in sampleWords.indices { try? await read(sample + String(number)) }
    }

    /// The word whose picture is to be read in place of `picture`; nil when that is a file.
    static func sampleWord(_ picture: String) -> String? {
        guard picture.hasPrefix(sample), let number = Int(picture.dropFirst(sample.count)) else { return nil }
        return sampleWords.indices.contains(number) ? sampleWords[number] : nil
    }

    private static func run(on picture: String) async throws -> ReadText {
        guard let program = Bundle.main.executableURL else { throw Failure() }
        let process = Process()
        process.executableURL = program
        process.arguments = [argument, picture]
        process.standardError = FileHandle.nullDevice
        process.qualityOfService = .userInitiated
        let output = Pipe()
        process.standardOutput = output
        try process.run()
        let deadline = Task {
            try await Task.sleep(for: timeout)
            process.terminate()
        }
        defer { deadline.cancel() }
        let data = await Task.detached { output.fileHandleForReading.readDataToEndOfFile() }.value
        guard let found = try? JSONDecoder().decode(ReadText.self, from: data) else { throw Failure() }
        return found
    }

    private static func picture(_ file: URL) -> CGImage? {
        CGImageSourceCreateWithURL(file as CFURL, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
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

    static func read(_ image: CGImage) throws -> ReadText {
        var found = ReadText()
        // The quick way knows fewer letters, but works where macOS's better model doesn't load.
        found.lines = try (try? lines(in: image, .accurate)) ?? lines(in: image, .fast)
        if found.lines.isEmpty { found.codes = (try? codes(in: image)) ?? [] }
        return found
    }

    private static func lines(
        in image: CGImage, _ level: VNRequestTextRecognitionLevel
    ) throws -> [ReadText.Line] {
        let size = CGSize(width: image.width, height: image.height)
        return try PicturePieces.pieces(of: image).flatMap { piece in
            let parts = try PicturePieces.parts(of: image, piece).map { part in
                // Each part's memory goes before the next one's comes.
                try autoreleasepool {
                    try lines(inPart: part.image, level).map { line in
                        ReadText.Line(text: line.text, frame: PicturePieces.frame(line.frame, in: part.rect, of: size))
                    }
                }
            }
            return ReadText.joined(parts)
        }
    }

    private static func lines(
        inPart image: CGImage, _ level: VNRequestTextRecognitionLevel
    ) throws -> [ReadText.Line] {
        let larger = try PicturePieces.enlarged(image).map { try lines(inBothLanguages: $0, level) } ?? []
        // Now and then it finds nothing in a line that it reads in its own size.
        return larger.isEmpty ? try lines(inBothLanguages: image, level) : larger
    }

    private static func lines(
        inBothLanguages image: CGImage, _ level: VNRequestTextRecognitionLevel
    ) throws -> [ReadText.Line] {
        // No language is named: that would keep it from finding others.
        let found = try lines(of: image, level, languages: [])
        guard level == .accurate, let hindi = try? lines(of: image, level, languages: ["hi-IN", "en-US"]),
            hindi.contains(where: { HindiLines.hasHindi($0.text) })
        else { return found }
        let english = (try? lines(of: image, level, languages: ["en-US"])) ?? []
        return HindiLines.corrected(found, hindi: hindi, english: english)
    }

    /// The lines in `image` read as text in `languages`, or in those macOS finds if none are given.
    private static func lines(
        of image: CGImage, _ level: VNRequestTextRecognitionLevel, languages: [String]
    ) throws -> [ReadText.Line] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = level
        request.automaticallyDetectsLanguage = languages.isEmpty
        if !languages.isEmpty { request.recognitionLanguages = languages }
        request.usesLanguageCorrection = true
        try VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap { line in
            // What it takes for Hindi in other scripts it is hardly sure of.
            line.topCandidates(1).first.flatMap { text in
                languages.isEmpty || text.confidence >= 0.5
                    ? ReadText.Line(text: text.string, frame: line.boundingBox) : nil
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
