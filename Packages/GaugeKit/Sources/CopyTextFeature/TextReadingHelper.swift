import CoreText
import Foundation
import ImageIO
import Vision

/// Reads the text in a picture, in a process of its own: macOS's text recognition takes about 200 MB, which
/// are gone with the process. The process is Gauge's own program, started with an argument.
public enum TextReadingHelper {
    static let argument = "--read-text"
    /// In place of a picture: reads one with a single word. macOS prepares its models at an app's first
    /// reading, which takes up to a minute, and keeps them.
    private static let sample = "sample"
    /// How long it may take, also the first time.
    static let timeout: Duration = .seconds(120)

    struct Failure: Error {}

    /// In the process that is to read a text: does so and ends it. Otherwise does nothing. Call it before
    /// anything else of the app starts.
    public static func runIfAsked() {
        let arguments = CommandLine.arguments
        guard arguments.count == 3, arguments[1] == argument else { return }
        let image = arguments[2] == sample ? sampleImage() : picture(URL(filePath: arguments[2]))
        guard let image, let found = try? read(image), let data = try? JSONEncoder().encode(found) else {
            exit(1)
        }
        FileHandle.standardOutput.write(data)
        exit(0)
    }

    /// What is in the picture `file`, found by a process that ends with that.
    static func readInOwnProcess(_ file: URL) async throws -> ReadText { try await run(on: file.path) }

    /// Has macOS prepare its models, so the first text is read as fast as any other.
    static func prepare() async { _ = try? await run(on: sample) }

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

    private static func sampleImage() -> CGImage? {
        guard
            let context = CGContext(
                data: nil, width: 400, height: 120, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 400, height: 120))
        context.textPosition = CGPoint(x: 30, y: 40)
        let font = CTFontCreateUIFontForLanguage(.system, 60, nil)
        // not a text: only macOS reads it.
        let word = CFAttributedStringCreate(nil, "Gauge" as CFString, [kCTFontAttributeName: font] as CFDictionary)
        if let word { CTLineDraw(CTLineCreateWithAttributedString(word), context) }
        return context.makeImage()
    }

    private static func read(_ image: CGImage) throws -> ReadText {
        var found = ReadText()
        // The quick way knows fewer letters, but works where macOS's better model doesn't load.
        found.lines = try (try? lines(in: image, .accurate)) ?? lines(in: image, .fast)
        if found.lines.isEmpty { found.codes = (try? codes(in: image)) ?? [] }
        return found
    }

    private static func lines(
        in image: CGImage, _ level: VNRequestTextRecognitionLevel
    ) throws -> [ReadText.Line] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = level
        // No languages are named: that would keep it from finding others.
        request.automaticallyDetectsLanguage = true
        request.usesLanguageCorrection = true
        try VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap { line in
            line.topCandidates(1).first.map { ReadText.Line(text: $0.string, frame: line.boundingBox) }
        }
    }

    private static func codes(in image: CGImage) throws -> [String] {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr, .microQR, .aztec, .dataMatrix]
        try VNImageRequestHandler(cgImage: image).perform([request])
        return (request.results ?? []).compactMap(\.payloadStringValue)
    }
}
