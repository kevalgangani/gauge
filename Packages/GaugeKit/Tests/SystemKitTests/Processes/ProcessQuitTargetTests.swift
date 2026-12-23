import Darwin
import Testing

@testable import SystemKit

/// Pins what quitting a row would end, and what may never be ended.
struct ProcessQuitTargetTests {
    private func subject(_ processes: [FakeProcessTree.Process]) throws -> ProcessSubject {
        try #require(appRows(FakeProcessTree(processes)).first).subject
    }

    @Test func quittingAnAppEndsItsMainProcessOnly() throws {
        let subject = try subject([
            .init(pid: 10, path: Paths.chromeMain), .init(pid: 11, path: Paths.chromeHelper, parent: 10),
        ])
        #expect(subject.quitTargets.map(\.pid) == [10])
    }

    /// Some apps start their helpers from their own main executable.
    @Test func aHelperRunningTheMainExecutableIsNotTheApp() throws {
        let subject = try subject([
            .init(pid: 10, path: Paths.chromeMain), .init(pid: 11, path: Paths.chromeMain, parent: 10),
        ])
        #expect(subject.quitTargets.map(\.pid) == [10])
    }

    @Test func everyOpenCopyOfAnAppIsQuit() throws {
        let subject = try subject([
            .init(pid: 10, path: Paths.chromeMain), .init(pid: 20, path: Paths.chromeMain, parent: 5),
        ])
        #expect(subject.quitTargets.map(\.pid) == [10, 20])
    }

    /// Python is an app bundle's main executable, but two scripts have nothing to do with each
    /// other: ending the runaway one mustn't end the other.
    @Test(arguments: [nil, 5, 6] as [Int32?])
    func runsOfACommandLineProgramAreQuitOneByOne(responsible: Int32?) {
        let tree = FakeProcessTree([
            .init(pid: 5, path: Paths.terminalMain), .init(pid: 6, path: "/usr/sbin/sshd"),
            .init(pid: 10, path: Paths.pythonMain, responsible: responsible, isListed: false),
            .init(pid: 20, path: Paths.pythonMain, responsible: responsible, isListed: false),
        ])
        let runs = appRows(tree).map(\.subject).filter { $0.name == "p10" || $0.name == "p20" }
        #expect(runs.map { $0.quitTargets.map(\.pid) }.sorted { $0[0] < $1[0] } == [[10], [20]])
        #expect(runs.allSatisfy { $0.appPath == nil && $0.filePath == Paths.pythonMain })
    }

    /// A browser run by a test tool beside the one the user has open.
    @Test func aRunMacOSDoesntListIsNotQuitWithTheApp() throws {
        let subject = try subject([
            .init(pid: 10, path: Paths.chromeMain), .init(pid: 20, path: Paths.chromeMain, isListed: false),
        ])
        #expect(subject.quitTargets.map(\.pid) == [10])
    }

    @Test func withoutAMainProcessWhatIsLeftIsQuit() throws {
        let subject = try subject([
            .init(pid: 11, path: Paths.chromeHelper), .init(pid: 12, path: Paths.chromeHelper),
        ])
        #expect(subject.quitTargets.map(\.pid) == [11, 12])
    }

    // MARK: - Protected

    @Test func gaugeIsNeverQuit() throws {
        let gauge = "/Applications/Gauge.app/Contents/MacOS/Gauge"
        #expect(try subject([.init(pid: FakeProcessTree.gauge, path: gauge)]).quitTargets.isEmpty)
    }

    @Test(arguments: [
        "/System/Library/CoreServices/loginwindow.app/Contents/MacOS/loginwindow",
        "/System/Library/PrivateFrameworks/SkyLight.framework/Resources/WindowServer", "/sbin/launchd",
    ])
    func processesTheSessionRunsOnAreNeverQuit(path: String) throws {
        #expect(try subject([.init(pid: 400, path: path)]).quitTargets.isEmpty)
    }

    /// An executable whose path can't be read is still known by its command name.
    @Test func aSessionProcessWithoutAPathIsNeverQuit() throws {
        #expect(try subject([.init(pid: 400, path: nil, command: "loginwindow")]).quitTargets.isEmpty)
        #expect(try subject([.init(pid: 400, path: nil, command: "node")]).quitTargets.map(\.pid) == [400])
    }

    @Test func otherUsersProcessesAreNeverQuit() throws {
        #expect(try subject([.init(pid: 400, path: "/usr/sbin/mDNSResponder", user: 65)]).quitTargets.isEmpty)
        #expect(try subject([.init(pid: 401, path: Paths.chromeMain, user: 502)]).quitTargets.isEmpty)
    }

    /// The app may be open in another user's session too, or run a helper as root.
    @Test func onlyTheUsersOwnCopyOfAnAppIsQuit() throws {
        let subject = try subject([
            .init(pid: 10, path: Paths.chromeMain), .init(pid: 20, path: Paths.chromeMain, user: 502),
            .init(pid: 30, path: Paths.chromeHelper, user: 0),
        ])
        #expect(subject.quitTargets.map(\.pid) == [10])
    }

    @Test func protectionHoldsWithoutGrouping() {
        let tree = FakeProcessTree([
            .init(pid: 400, path: "/System/Library/CoreServices/loginwindow.app/Contents/MacOS/loginwindow"),
            .init(pid: FakeProcessTree.gauge, path: "/Applications/Gauge.app/Contents/MacOS/Gauge"),
            .init(pid: 401, path: "/usr/libexec/root", user: 0), .init(pid: 402, path: "/usr/bin/yes"),
        ])
        let samples = tree.running.map { ProcessSample(pid: $0.pid, name: "", value: 1) }
        let rows = tree.directory.owners().rows(for: samples, byApp: false, limit: 9, adding: +, rankedBy: { $0 })
        #expect(rows.flatMap(\.subject.quitTargets).map(\.pid) == [402])
    }

    /// 0 and negative pids mean whole groups of processes, and 1 is launchd. Nothing is
    /// signalled here: `send` only notes what it was asked.
    @Test func signalsOnlyEverGoToOneProcess() {
        var sent: [[Int32]] = []
        func end(_ pid: Int32, force: Bool, result: Int32 = 0) -> Bool {
            Processes.end(pid, force: force) { pid, signal in
                sent.append([pid, signal])
                return result
            }
        }
        for pid in [Int32.min, -1, 0, 1] { #expect(!end(pid, force: true)) }
        #expect(sent.isEmpty)
        #expect(end(402, force: false))
        #expect(end(402, force: true))
        #expect(!end(402, force: true, result: -1))
        #expect(sent == [[402, SIGTERM], [402, SIGKILL], [402, SIGKILL]])
    }

    // MARK: - Show and Show in Finder

    @Test func anAppWithWindowsCanBeShown() {
        let tree = FakeProcessTree([
            .init(pid: 10, path: Paths.chromeMain), .init(pid: 11, path: Paths.chromeHelper),
        ])
        #expect(appRows(tree).first?.subject.showTargets.isEmpty == true)
        tree.setWindows(all: [10])  // minimized, or on another desktop
        #expect(appRows(tree).first?.subject.showTargets.map(\.pid) == [10])
        tree.setWindows(all: [11])  // drawn by its helper
        #expect(appRows(tree).first?.subject.showTargets.map(\.pid) == [10])
    }

    /// Menu bar apps keep hidden windows around, which there is no point in showing.
    @Test func anAppWithoutADockIconNeedsAWindowOnScreen() {
        let tree = FakeProcessTree([.init(pid: 10, path: Paths.chromeMain)])
        tree.makeAgent(Paths.chrome)
        tree.setWindows(all: [10])
        #expect(appRows(tree).first?.subject.showTargets.isEmpty == true)
        tree.setWindows(onScreen: [10], all: [10])
        #expect(appRows(tree).first?.subject.showTargets.map(\.pid) == [10])
    }

    @Test func aSingleProcessIsFoundByItsExecutable() {
        let tree = FakeProcessTree([
            .init(pid: 10, path: Paths.chromeMain), .init(pid: 11, path: Paths.chromeHelper),
        ])
        tree.setWindows(all: [10])
        let samples = tree.running.map { ProcessSample(pid: $0.pid, name: "", value: 1) }
        let rows = tree.directory.owners().rows(for: samples, byApp: false, limit: 9, adding: +, rankedBy: { $0 })
        // The main process is still the app; a helper is only itself.
        #expect(rows.map(\.subject.filePath) == [Paths.chrome, Paths.chromeHelper])
        #expect(rows.map(\.subject.appPath) == [Paths.chrome, nil])
        #expect(rows.map(\.subject.showTargets.count) == [1, 0])
    }
}
