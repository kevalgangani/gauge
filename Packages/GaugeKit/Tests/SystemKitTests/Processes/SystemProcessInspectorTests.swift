import Foundation
import Testing

@testable import SystemKit

/// Reads the real process table. The one process followed here is a `sleep` the test starts.
struct SystemProcessInspectorTests {
    private let inspector = SystemProcessInspector()

    @Test func followsAProcessFromStartToEnd() throws {
        let sleep = Process()
        sleep.executableURL = URL(filePath: "/bin/sleep")
        sleep.arguments = ["30"]
        try sleep.run()
        let pid = sleep.processIdentifier
        let record = inspector.process(pid)
        let path = inspector.executablePath(of: pid)
        let isListed = inspector.processes().contains { $0.identity == record?.identity }
        sleep.terminate()
        sleep.waitUntilExit()

        let started = Double(try #require(record).identity.startedAt) / 1_000_000
        #expect(record?.identity.pid == pid)
        #expect(record?.userID == getuid())
        #expect(record?.parentPID == getpid())
        #expect(abs(Date.now.timeIntervalSince1970 - started) < 60)
        #expect(isListed)
        #expect(path == "/bin/sleep")
        #expect(inspector.process(pid)?.identity != record?.identity)
    }

    @Test func readsAnAppsNameAndMainExecutable() {
        let finder = inspector.appBundle(at: "/System/Library/CoreServices/Finder.app")
        #expect(!finder.name.isEmpty)
        #expect(!finder.name.hasSuffix(".app"))
        #expect(finder.executablePath == "/System/Library/CoreServices/Finder.app/Contents/MacOS/Finder")
        #expect(!finder.isAgent)
        #expect(inspector.appBundle(at: "/nowhere/None.app").executablePath == nil)
    }

    @Test func aSystemWideLookupKnowsThisProcess() {
        let owners = ProcessDirectory().owners()
        #expect(owners.processes[getpid()]?.identity.pid == getpid())
        #expect(owners.processes[getpid()]?.mayQuit == false)
        #expect(owners.processes[1]?.mayQuit == false)
    }
}
