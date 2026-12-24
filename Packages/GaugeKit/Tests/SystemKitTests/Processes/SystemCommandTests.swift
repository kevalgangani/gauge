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
    /// their level until Gauge was started again.
    @Test func everyCommandComesBack() async throws {
        for _ in 0..<750 {
            try await withThrowingTaskGroup(of: Data.self) { group in
                for _ in 0..<8 {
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

    /// A command that ignores being asked to stop, with a child still holding its output,
    /// is given up on rather than waited for.
    @Test func givesUpOnACommandThatIgnoresStopping() async {
        let started = ContinuousClock.now
        await #expect(throws: SystemKitError.self) {
            try await SystemCommand.run(
                executable: "/bin/sh", arguments: ["-c", "trap '' TERM; sleep 30"], timeout: .milliseconds(200))
        }
        #expect(ContinuousClock.now - started < .seconds(5))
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

    @Test func aFailingCommandThrows() async {
        await #expect(throws: SystemKitError.self) {
            try await SystemCommand.run(executable: "/usr/bin/false", arguments: [], timeout: .seconds(5))
        }
    }
}
