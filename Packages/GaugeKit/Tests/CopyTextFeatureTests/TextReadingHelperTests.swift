import CoreGraphics
import Foundation
import GaugeTestSupport
import Testing
import Vision
import os

@testable import CopyTextFeature

/// Pins what a process that reads a text is started with, how it ends, and which pictures it makes smaller. The
/// process is a script: the real one is never started here.
@Suite struct TextReadingHelperTests {
    private struct Failure: Error {}

    /// Runs `body` in a folder of its own, which is deleted after it.
    func inFolder(_ body: (URL) async throws -> Void) async throws {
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
            let found = try await TextReadingHelper.run(program, on: "/made-up/a.png", for: .searching)
            #expect(found.codes == ["--read-text-to-search", "/made-up/a.png", "", "3"])
            let copied = try await TextReadingHelper.run(program, on: "/made-up/a.png", [.hindi, .thai])
            #expect(copied.codes == ["--read-text", "/made-up/a.png", "hindi,thai", "3"])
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

    @Test func itGivesTheLinesAndNoCodes() async throws {
        let file = URL(filePath: "/made-up/a.png")
        let text = try await TextReadingHelper.text(in: file) { picture in
            #expect(picture == file.path)
            return found(["first", " ", "second"], codes: ["code"])
        }
        #expect(text == "first\nsecond")
        // What a code says can be a key, as those for signing in do.
        #expect(try await TextReadingHelper.text(in: file) { _ in found([], codes: ["code"]) } == "")
        await #expect(throws: Failure.self) { try await TextReadingHelper.text(in: file) { _ in throw Failure() } }
    }

    private func text(_ commands: String) async throws -> String? {
        var text: String?
        try await inFolder { folder in
            let program = try script(commands, in: folder)
            text = try await TextReadingHelper.text(
                in: folder.appending(path: "a.png"), priority: .background, program: program)
        }
        return text
    }

    /// Only what the process says of the picture is an answer. Everything else may pass.
    @Test func aProcessThatDiesDidNotLook() async throws {
        #expect(try await text("exit \(TextReadingHelper.unreadable)") == "")
        #expect(try await text("kill -9 $$") == nil)
        #expect(try await text("kill -TERM $$") == nil)
        #expect(try await text("exit 1") == nil)
        #expect(try await text("echo nonsense") == nil)
    }

    /// Each ends before, while or after somebody waits for it. However it falls, all come back.
    @Test(.timeLimit(.minutes(2))) func manyThatEndAtOnceAllComeBack() async throws {
        try await inFolder { folder in
            let program = try script("exit 1", in: folder)
            let file = folder.appending(path: "a.png")
            await withTaskGroup(of: Bool.self) { group in
                for _ in 0..<16 {
                    group.addTask {
                        for _ in 0..<25 {
                            let text = try? await TextReadingHelper.text(
                                in: file, priority: .userInitiated, program: program)
                            guard text == .some(nil) else { return false }
                        }
                        return true
                    }
                }
                for await areUnanswered in group { #expect(areUnanswered) }
            }
        }
    }

    /// A process it started has the output still open.
    @Test(.timeLimit(.minutes(1))) func whatItStartedDoesNotHoldItUp() async throws {
        try await inFolder { folder in
            let file = folder.appending(path: "a.png")
            let started = folder.appending(path: "started")
            let found = #"{"lines":[{"text":"a","frame":[[0,0],[1,1]]}],"codes":[]}"#
            for (answer, expected) in [("", nil), (found, "a")] {
                let program = try script(
                    "/bin/sleep 300 &\necho $! > '\(started.path)'\nprintf '%s' '\(answer)'", in: folder)
                let start = ContinuousClock.now
                let text = try await TextReadingHelper.text(in: file, priority: .userInitiated, program: program)
                #expect(text == expected)
                #expect(ContinuousClock.now - start < .seconds(20))
                let process = try String(contentsOf: started, encoding: .utf8)
                kill(try #require(pid_t(process.trimmingCharacters(in: .whitespacesAndNewlines))), SIGKILL)
            }
        }
    }

    @Test(.timeLimit(.minutes(1))) func oneThatDoesNotListenIsKilled() async throws {
        try await inFolder { folder in
            let started = folder.appending(path: "started")
            let program = try script(
                "trap '' TERM\necho $$ > '\(started.path)'\nwhile :; do /bin/sleep 1; done", in: folder)
            await #expect(throws: TextReadingHelper.Failure.self) {
                try await TextReadingHelper.run(program, on: "x", timeout: .seconds(1))
            }
            let text = try String(contentsOf: started, encoding: .utf8)
            let process = try #require(pid_t(text.trimmingCharacters(in: .whitespacesAndNewlines)))
            #expect(await waitUntil { kill(process, 0) != 0 })
        }
    }

    /// Cancelled before, while and after it starts and ends.
    @Test(.timeLimit(.minutes(1))) func cancelledAtAnyMomentItComesBack() async throws {
        try await inFolder { folder in
            let program = try script("exit 1", in: folder)
            await withTaskGroup(of: Void.self) { group in
                for number in 0..<200 {
                    group.addTask {
                        let task = Task { try await TextReadingHelper.run(program, on: "x") }
                        try? await Task.sleep(for: .microseconds(number * 100))
                        task.cancel()
                        _ = await task.result
                    }
                }
            }
        }
    }

    @Test func aProgramThatIsGoneIsNoAnswer() async throws {
        for program in [URL(filePath: "/made-up/Gauge"), nil] {
            await #expect(throws: (any Error).self) {
                try await TextReadingHelper.text(
                    in: URL(filePath: "/made-up/a.png"), priority: .background, program: program)
            }
        }
    }

    // MARK: In the process

    @Test func itSaysWhetherThePictureIsToBlame() async throws {
        try await inFolder { folder in
            let file = folder.appending(path: "a.png")
            try Data("no picture".utf8).write(to: file)
            #expect(TextReadingHelper.reply(to: file.path, [], for: .searching).status == TextReadingHelper.unreadable)
            try FileManager.default.removeItem(at: file)
            #expect(TextReadingHelper.reply(to: file.path, [], for: .searching).status == 1)
        }
    }

    /// Copy Text has to give something now. What is kept for the search can wait for the better model.
    @Test func onlyCopyTextTakesThePoorerReading() throws {
        let context = try #require(
            CGContext(
                data: nil, width: 40, height: 40, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue))
        let image = try #require(context.makeImage())
        func read(_ purpose: TextReadingHelper.Purpose) throws -> ReadText {
            try TextReadingHelper.read(image, [], for: purpose) { _, level, _ in
                guard level == .fast else { throw Failure() }
                return found(["poor"]).lines
            }
        }
        #expect(try read(.copying) == found(["poor"]))
        #expect(throws: Failure.self) { try read(.searching) }
    }

    /// After a crash of Gauge nobody else ends the process.
    @Test func itNoticesThatItsParentIsGone() async throws {
        let parent = Process()
        parent.executableURL = URL(filePath: "/bin/sleep")
        parent.arguments = ["60"]
        try parent.run()
        let ends = OSAllocatedUnfairLock(initialState: 0)
        TextReadingHelper.whenGone(parent.processIdentifier) { ends.withLock { $0 += 1 } }
        try await Task.sleep(for: .milliseconds(50))
        #expect(ends.withLock { $0 } == 0)
        parent.terminate()
        #expect(await waitUntil { ends.withLock { $0 } > 0 })
        // It was gone before anybody looked.
        parent.waitUntilExit()
        let late = OSAllocatedUnfairLock(initialState: 0)
        TextReadingHelper.whenGone(parent.processIdentifier) { late.withLock { $0 += 1 } }
        #expect(await waitUntil { late.withLock { $0 } > 0 })
    }
}
