import Foundation
import Testing

@testable import SystemKit

@Suite struct SystemCommandTests {
    @Test func returnsTheCommandsOutput() async throws {
        let data = try await SystemCommand.run(
            executable: "/bin/echo", arguments: ["hello"], timeout: .seconds(5))
        #expect(String(bytes: data, encoding: .utf8) == "hello\n")
    }

    /// A Mac with many paired devices prints more than a pipe holds; reading must not stall.
    @Test func readsOutputLargerThanAPipeBuffer() async throws {
        let data = try await SystemCommand.run(
            executable: "/bin/dd", arguments: ["if=/dev/zero", "bs=1024", "count=200"], timeout: .seconds(5))
        #expect(data.count == 200 * 1024)
    }

    /// Now and then the end of a command was missed, and whoever waited for it did so for good: AirPods kept
    /// their level until Gauge was started again. That happened to one in 700, so there are many.
    @Test func everyCommandComesBack() async throws {
        for _ in 0..<30 {
            try await withThrowingTaskGroup(of: Data.self) { group in
                for _ in 0..<200 {
                    group.addTask {
                        try await SystemCommand.run(executable: "/bin/echo", arguments: ["x"], timeout: .seconds(60))
                    }
                }
                for try await data in group { #expect(data.count == 2) }
            }
        }
    }

    /// A hung report must not hold up the reader: it is stopped and reported as an error.
    @Test func stopsACommandThatRunsTooLong() async {
        let started = ContinuousClock.now
        await #expect(throws: SystemKitError.self) {
            try await SystemCommand.run(executable: "/bin/sleep", arguments: ["10"], timeout: .milliseconds(200))
        }
        #expect(ContinuousClock.now - started < .seconds(5))
    }

    /// It has ended, but what it left behind holds its output open, so nobody knows whether that is all.
    @Test func givesUpOnOutputThatAChildKeepsOpen() async {
        let started = ContinuousClock.now
        await #expect(throws: SystemKitError.commandFailed("/bin/sh")) {
            try await SystemCommand.run(
                executable: "/bin/sh", arguments: ["-c", "echo x; sleep 20 &"], timeout: .milliseconds(300))
        }
        #expect(ContinuousClock.now - started < .seconds(10))
    }

    /// A command that ignores being asked to stop is given up on rather than waited for, and killed.
    @Test func killsACommandThatIgnoresStopping() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let started = ContinuousClock.now
        await #expect(throws: SystemKitError.commandFailed("/bin/sh")) {
            try await SystemCommand.run(
                executable: "/bin/sh", arguments: ["-c", "trap '' TERM; echo $$ > '\(file.path())'; sleep 20; :"],
                timeout: .seconds(1))
        }
        #expect(ContinuousClock.now - started < .seconds(10))
        let text = try String(contentsOf: file, encoding: .utf8)
        let pid = try #require(pid_t(text.trimmingCharacters(in: .newlines)))
        let deadline = ContinuousClock.now + .seconds(15)
        while kill(pid, 0) == 0, ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
        #expect(kill(pid, 0) != 0)
    }

    /// Cancelling the caller stops the command at once instead of waiting for it or the
    /// time limit, so a closed dropdown leaves no nettop behind.
    @Test func cancellingStopsTheCommand() async {
        let started = ContinuousClock.now
        let run = Task {
            try await SystemCommand.run(executable: "/bin/sleep", arguments: ["10"], timeout: .seconds(30))
        }
        try? await Task.sleep(for: .milliseconds(200))
        run.cancel()
        await #expect(throws: CancellationError.self) { try await run.value }
        #expect(ContinuousClock.now - started < .seconds(5))
    }

    /// Before it is started, while it is, as it prints and as it ends: one answer each time, and no crash.
    @Test func cancellingAtAnyMomentGivesOneAnswer() async {
        for moment in 0..<400 {
            let run = Task {
                try await SystemCommand.run(executable: "/bin/echo", arguments: ["x"], timeout: .seconds(60))
            }
            if moment > 0 { try? await Task.sleep(for: .microseconds(moment * 10)) }
            run.cancel()
            switch await run.result {
            case .success(let data): #expect(data.count == 2)
            case .failure(let error): #expect(error is CancellationError)
            }
        }
    }

    @Test func aCommandThatIsNotThereThrows() async {
        await #expect(throws: SystemKitError.commandFailed("/usr/bin/no-such-command")) {
            try await SystemCommand.run(executable: "/usr/bin/no-such-command", arguments: [], timeout: .seconds(5))
        }
    }

    @Test func aFailingCommandThrows() async {
        await #expect(throws: SystemKitError.self) {
            try await SystemCommand.run(executable: "/usr/bin/false", arguments: [], timeout: .seconds(5))
        }
    }
}
