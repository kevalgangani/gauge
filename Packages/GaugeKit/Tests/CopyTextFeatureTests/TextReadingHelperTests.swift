import CoreGraphics
import Foundation
import GaugeTestSupport
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import CopyTextFeature

/// Pins what a process that reads a text is started with, how it ends, and which pictures it makes smaller. The
/// process is a script: the real one is never started here.
@Suite struct TextReadingHelperTests {
    private struct Failure: Error {}

    /// Runs `body` in a folder of its own, which is deleted after it.
    private func inFolder(_ body: (URL) async throws -> Void) async throws {
        let folder = FileManager.default.temporaryDirectory
            .appending(path: "gauge-helper-tests-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        try await body(folder)
    }

    private func script(_ text: String, in folder: URL) throws -> URL {
        let file = folder.appending(path: "script")
        try Data("#!/bin/sh\n\(text)\n".utf8).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: file.path)
        return file
    }

    private func found(_ lines: [String], codes: [String] = []) -> ReadText {
        ReadText(lines: lines.map { ReadText.Line(text: $0, frame: .zero) }, codes: codes)
    }

    // MARK: The process

    /// The priority is the process's own, not only that of whoever waits for it.
    @Test func thePriorityIsThatOfTheProcess() async throws {
        try await inFolder { folder in
            let program = try script(#"echo "{\"lines\":[],\"codes\":[\"$(ps -o pri= -p $$)\"]}""#, in: folder)
            func priority(_ wanted: QualityOfService) async throws -> Int {
                let found = try await TextReadingHelper.run(program, on: "x", priority: wanted)
                return try #require(found.codes.first.flatMap { Int($0.trimmingCharacters(in: .whitespaces)) })
            }
            let (background, standard) = (try await priority(.background), try await priority(.userInitiated))
            #expect(background < standard, "\(background) and \(standard)")
        }
    }

    @Test func itIsToldThePictureAndNoScripts() async throws {
        try await inFolder { folder in
            let program = try script(#"echo "{\"lines\":[],\"codes\":[\"$1\",\"$2\",\"$3\",\"$#\"]}""#, in: folder)
            let found = try await TextReadingHelper.run(program, on: "/made-up/a.png", priority: .background)
            #expect(found.codes == ["--read-text", "/made-up/a.png", "", "3"])
        }
    }

    @Test func itEndsWithTheTaskThatWaitsForIt() async throws {
        try await inFolder { folder in
            let started = folder.appending(path: "started")
            let program = try script("echo $$ > '\(started.path)'\nexec /bin/sleep 60", in: folder)
            let task = Task { try await TextReadingHelper.run(program, on: "x", priority: .background) }
            var process: pid_t?
            #expect(
                await waitUntil {
                    let text = try? String(contentsOf: started, encoding: .utf8)
                    process = text.flatMap { pid_t($0.trimmingCharacters(in: .whitespacesAndNewlines)) }
                    return process != nil
                })
            let start = ContinuousClock.now
            task.cancel()
            await #expect(throws: CancellationError.self) { try await task.value }
            #expect(ContinuousClock.now - start < .seconds(30))
            let id = try #require(process)
            #expect(await waitUntil { kill(id, 0) != 0 })
        }
    }

    @Test func stoppedBeforeItBeginsItStartsNothing() async throws {
        try await inFolder { folder in
            let started = folder.appending(path: "started")
            let program = try script("touch '\(started.path)'", in: folder)
            let task = Task {
                while !Task.isCancelled { await Task.yield() }
                return try await TextReadingHelper.run(program, on: "x", priority: .background)
            }
            task.cancel()
            await #expect(throws: CancellationError.self) { try await task.value }
            #expect(!FileManager.default.fileExists(atPath: started.path))
        }
    }

    @Test func itDoesNotRunForever() async throws {
        try await inFolder { folder in
            let program = try script("exec /bin/sleep 60", in: folder)
            await #expect(throws: TextReadingHelper.Failure.self) {
                try await TextReadingHelper.run(
                    program, on: "x", priority: .background, timeout: .milliseconds(50))
            }
        }
    }

    // MARK: The text

    @Test func itGivesTheLinesAndNoCodes() async {
        let file = URL(filePath: "/made-up/a.png")
        let text = await TextReadingHelper.text(in: file) { picture in
            #expect(picture == file.path)
            return found(["first", " ", "second"], codes: ["code"])
        }
        #expect(text == "first\nsecond")
        // What a code says can be a key, as those for signing in do.
        #expect(await TextReadingHelper.text(in: file) { _ in found([], codes: ["code"]) } == nil)
        #expect(await TextReadingHelper.text(in: file) { _ in throw Failure() } == nil)
    }

    // MARK: The picture

    private func save(_ width: Int, _ height: Int, orientation: Int? = nil, in folder: URL) throws -> URL {
        let context = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        let file = folder.appending(path: "a.png")
        let target = try #require(
            CGImageDestinationCreateWithURL(file as CFURL, UTType.png.identifier as CFString, 1, nil))
        let properties = orientation.map { [kCGImagePropertyOrientation: $0] as CFDictionary }
        CGImageDestinationAddImage(target, try #require(context.makeImage()), properties)
        try #require(CGImageDestinationFinalize(target))
        return file
    }

    /// A whole display is read as it is, as large as they come.
    @Test func anAreaOfADisplayKeepsItsSize() async throws {
        try await inFolder { folder in
            let image = try #require(TextReadingHelper.picture(try save(7_680, 4_320, in: folder)))
            #expect(image.width == 7_680 && image.height == 4_320)
        }
    }

    @Test func aHugePictureIsReadSmaller() async throws {
        try await inFolder { folder in
            let image = try #require(TextReadingHelper.picture(try save(16_000, 5_000, in: folder)))
            #expect(image.width * image.height <= TextReadingHelper.largest)
            #expect(image.width * image.height > TextReadingHelper.largest * 9 / 10)
            #expect(abs(Double(image.width) / Double(image.height) - 3.2) < 0.01)
        }
    }

    /// A photo from a phone is saved on its side, with a note how it is held.
    @Test func aTurnedPictureIsReadUpright() async throws {
        try await inFolder { folder in
            let image = try #require(TextReadingHelper.picture(try save(60, 40, orientation: 6, in: folder)))
            #expect(image.width == 40 && image.height == 60)
        }
    }
}
