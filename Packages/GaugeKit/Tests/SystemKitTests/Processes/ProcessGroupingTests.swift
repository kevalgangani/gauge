import Testing

@testable import SystemKit

/// Pins which processes count as part of an app.
struct ProcessGroupingTests {
    @Test func helpersInsideTheBundleAreAddedToTheApp() throws {
        let crashHandler = Paths.chrome + "/Contents/Frameworks/Helpers/chrome_crashpad_handler"
        let rows = appRows(
            FakeProcessTree([.init(pid: 10, path: Paths.chromeMain), .init(pid: 11, path: crashHandler)]))
        let row = try #require(rows.first)
        #expect(rows.count == 1)
        #expect(row.value == 2)
        #expect(row.subject.id == .app(path: Paths.chrome))
        #expect(row.subject.name == "Google Chrome")
        #expect(row.subject.filePath == Paths.chrome)
    }

    @Test func helpersThatAreAppsThemselvesBelongToTheAppAroundThem() {
        let rows = appRows(
            FakeProcessTree([
                .init(pid: 10, path: Paths.chromeMain), .init(pid: 11, path: Paths.chromeHelper, parent: 10),
                .init(pid: 12, path: Paths.chromeHelper, parent: 10),
            ]))
        #expect(rows.map(\.subject.name) == ["Google Chrome"])
        #expect(rows.first?.value == 3)
    }

    /// The process macOS holds responsible decides, for a helper that lies in no app.
    @Test func webKitProcessesBelongToTheAppTheyWorkFor() {
        let rows = appRows(
            FakeProcessTree([
                .init(pid: 10, path: Paths.safariMain), .init(pid: 20, path: Paths.chromeMain),
                .init(pid: 30, path: Paths.webKit, responsible: 10),
                .init(pid: 31, path: Paths.webKit, responsible: 10),
                .init(pid: 32, path: Paths.webKit, responsible: 20),
            ]))
        #expect(rows.map(\.subject.name) == ["Safari", "Google Chrome"])
        #expect(rows.map(\.value) == [3, 2])
    }

    @Test func toolsStartedFromTerminalStaySeparate() {
        let tools = ["/bin/zsh", "/usr/bin/yes", "/opt/homebrew/bin/node", "/System/Library/Tools/ruby"]
        let rows = appRows(
            FakeProcessTree(
                [.init(pid: 10, path: Paths.terminalMain)]
                    + tools.enumerated().map { .init(pid: 11 + Int32($0), path: $1, parent: 10, responsible: 10) }))
        #expect(rows.map(\.value) == [1, 1, 1, 1, 1])
        #expect(rows.map(\.subject.name) == ["Terminal", "p11", "p12", "p13", "p14"])
    }

    /// Xcode's compilers lie in Xcode's bundle, whoever runs them.
    @Test func aToolInsideAnAppStaysSeparateWhenStartedFromAnotherApp() {
        let xcode = "/Applications/Xcode.app"
        let tools = xcode + "/Contents/Developer/Toolchains/XcodeDefault.xctoolchain/usr/bin/"
        let rows = appRows(
            FakeProcessTree([
                .init(pid: 10, path: Paths.terminalMain), .init(pid: 20, path: xcode + "/Contents/MacOS/Xcode"),
                .init(pid: 11, path: "/bin/zsh", parent: 10, responsible: 10),
                .init(pid: 12, path: tools + "swift-build", parent: 11, responsible: 10),
                .init(pid: 13, path: tools + "swift-frontend", parent: 12, responsible: 10),
                .init(pid: 21, path: tools + "swift-frontend", parent: 20, responsible: 20),
            ]))
        #expect(rows.map(\.subject.name) == ["Xcode", "Terminal", "p11", "p12", "p13"])
        #expect(rows.first?.value == 2)
    }

    /// A build started over SSH or by a build server while Xcode is closed isn't Xcode either.
    @Test func aToolInsideAnAppStaysSeparateWhenNoAppStartedIt() {
        let build = "/Applications/Xcode.app/Contents/Developer/usr/bin/xcodebuild"
        let rows = appRows(
            FakeProcessTree([
                .init(pid: 10, path: "/usr/libexec/sshd-session"),
                .init(pid: 11, path: build, parent: 10, responsible: 10),
                .init(pid: 12, path: build, parent: 10, responsible: 10),
            ]))
        #expect(rows.map(\.subject.name) == ["p10", "p11", "p12"])
        #expect(rows.map { $0.subject.quitTargets.map(\.pid) } == [[10], [11], [12]])
    }

    /// Python runs its app bundle's main executable, but macOS doesn't list it as an app.
    @Test func aCommandLineProgramInAnAppBundleStaysSeparate() {
        let python = FakeProcessTree.Process(
            pid: 11, path: Paths.pythonMain, parent: 10, responsible: 10, isListed: false)
        let tree = FakeProcessTree([.init(pid: 10, path: Paths.terminalMain), python])
        #expect(appRows(tree).map(\.subject.name) == ["Terminal", "p11"])
    }

    /// macOS lists an app only a moment after it has started.
    @Test func anAppIsRecognisedOnceMacOSListsIt() {
        var app = FakeProcessTree.Process(
            pid: 11, path: Paths.chromeMain, parent: 10, responsible: 10, isListed: false)
        let terminal = FakeProcessTree.Process(pid: 10, path: Paths.terminalMain)
        let tree = FakeProcessTree([terminal, app])
        let directory = tree.directory
        #expect(appRows(tree, directory).map(\.subject.name) == ["Terminal", "p11"])
        app.isListed = true
        tree.running = [terminal, app]
        #expect(appRows(tree, directory).map(\.subject.name) == ["Terminal", "Google Chrome"])
    }

    /// An app under development, run from Terminal, is still an app with its helpers.
    @Test func anAppStartedFromTerminalKeepsItsHelpers() {
        let rows = appRows(
            FakeProcessTree([
                .init(pid: 10, path: Paths.terminalMain),
                .init(pid: 11, path: Paths.chromeMain, parent: 10, responsible: 10),
                .init(pid: 12, path: Paths.chromeHelper, parent: 11, responsible: 10),
                .init(pid: 13, path: Paths.chromeHelper, parent: 12, responsible: 10),
            ]))
        #expect(rows.map(\.subject.name) == ["Google Chrome", "Terminal"])
        #expect(rows.first?.value == 3)
    }

    @Test func aHelperOfADaemonKeepsItsOwnRow() {
        let rows = appRows(
            FakeProcessTree([
                .init(pid: 10, path: "/usr/libexec/assistantd"), .init(pid: 11, path: Paths.webKit, responsible: 10),
            ]))
        #expect(rows.map(\.subject.name) == ["p10", "p11"])
    }

    @Test func offListsEveryProcess() {
        let tree = FakeProcessTree([
            .init(pid: 10, path: Paths.chromeMain), .init(pid: 11, path: Paths.chromeHelper),
        ])
        let samples = [
            ProcessSample(pid: 10, name: "Google Chrome", value: 1),
            ProcessSample(pid: 11, name: "Google Chrome Helper", value: 2),
        ]
        let rows = tree.directory.owners().rows(
            for: samples, byApp: false, limit: 5, adding: +, rankedBy: { $0 })
        #expect(rows.map(\.subject.name) == ["Google Chrome Helper", "Google Chrome"])
        #expect(rows.map(\.id) == [.process(pid: 11, startedAt: 11), .process(pid: 10, startedAt: 10)])
    }

    // MARK: - Owners that exit

    @Test func aHelperWhoseOwnerExitsGetsItsOwnRow() {
        let tree = FakeProcessTree([
            .init(pid: 10, path: Paths.safariMain), .init(pid: 30, path: Paths.webKit, responsible: 10),
        ])
        let directory = tree.directory
        #expect(appRows(tree, directory).map(\.subject.name) == ["Safari"])
        tree.running.removeFirst()
        #expect(appRows(tree, directory).map(\.subject.name) == ["p30"])
    }

    /// The owner's pid can go to an unrelated app while macOS still names it.
    @Test(arguments: [true, false])
    func aHelperIsNeverGivenToTheNextProcessWithItsOwnersPid(seenBefore: Bool) {
        let helper = FakeProcessTree.Process(pid: 30, path: Paths.webKit, responsible: 10)
        let tree = FakeProcessTree([.init(pid: 10, path: Paths.safariMain), helper])
        let directory = tree.directory
        if seenBefore { _ = directory.owners() }
        tree.running = [.init(pid: 10, path: Paths.chromeMain, startedAt: 99), helper]
        #expect(appRows(tree, directory).map(\.subject.name) == ["Google Chrome", "p30"])
    }

    @Test func helpersInTheBundleStayTheAppsAfterItsMainProcessExits() {
        let tree = FakeProcessTree([
            .init(pid: 10, path: Paths.chromeMain), .init(pid: 11, path: Paths.chromeHelper),
            .init(pid: 12, path: Paths.chromeHelper),
        ])
        let directory = tree.directory
        _ = directory.owners()
        tree.running.removeFirst()
        let rows = appRows(tree, directory)
        #expect(rows.map(\.subject.name) == ["Google Chrome"])
        #expect(rows.first?.value == 2)
    }

    // MARK: - Looking up once

    @Test func everyProcessIsLookedUpOnce() {
        let tree = FakeProcessTree([
            .init(pid: 10, path: Paths.safariMain), .init(pid: 20, path: "/bin/zsh", responsible: 10),
            .init(pid: 30, path: Paths.webKit, responsible: 10), .init(pid: 31, path: Paths.webKit),
        ])
        let directory = tree.directory
        for _ in 0..<3 { _ = directory.owners() }
        #expect(tree.pathLookups == 4)
        // Not for zsh: a tool outside any app has no owner to look up.
        #expect(tree.ownerLookups == 3)
        #expect(tree.bundleLookups == 1)
    }

    @Test func aReusedPidIsLookedUpAgain() {
        let tree = FakeProcessTree([.init(pid: 10, path: Paths.chromeHelper)])
        let directory = tree.directory
        #expect(appRows(tree, directory).map(\.subject.name) == ["Google Chrome"])
        tree.running = [.init(pid: 10, path: "/bin/zsh", startedAt: 99)]
        #expect(appRows(tree, directory).map(\.subject.name) == ["p10"])
    }

    /// A process seen between fork and exec still has its parent's path.
    @Test func aProcessThatRunsAnotherExecutableIsLookedUpAgain() {
        let tree = FakeProcessTree([.init(pid: 10, path: Paths.chromeMain)])
        let directory = tree.directory
        #expect(appRows(tree, directory).map(\.subject.name) == ["Google Chrome"])
        tree.running = [.init(pid: 10, path: "/usr/bin/clang")]
        #expect(appRows(tree, directory).map(\.subject.name) == ["p10"])
    }
}

/// Pins the order and length of a list.
struct ProcessRankingTests {
    private let tree = FakeProcessTree([
        .init(pid: 10, path: Paths.chromeMain), .init(pid: 11, path: Paths.chromeHelper),
        .init(pid: 12, path: Paths.chromeHelper), .init(pid: 20, path: "/bin/a"), .init(pid: 21, path: "/bin/b"),
    ])

    private func rows(_ values: [Int32: Int], byApp: Bool = true, limit: Int) -> [ProcessListRow<Int>] {
        tree.directory.owners().rows(
            for: values.map { ProcessSample(pid: $0.key, name: "p\($0.key)", value: $0.value) }, byApp: byApp,
            limit: limit, adding: +, rankedBy: { $0 })
    }

    /// Chrome's processes are each too small for the list, but not together.
    @Test func readingsAreAddedUpBeforeTheListIsCut() {
        let values: [Int32: Int] = [10: 4, 11: 4, 12: 4, 20: 10, 21: 9]
        #expect(rows(values, limit: 2).map(\.subject.name) == ["Google Chrome", "p20"])
        #expect(rows(values, limit: 2).map(\.value) == [12, 10])
        #expect(rows(values, byApp: false, limit: 2).map(\.subject.name) == ["p20", "p21"])
    }

    @Test func equalRowsKeepTheOrderOfTheirLowestPid() {
        #expect(rows([10: 1, 11: 2, 20: 3, 21: 3], limit: 5).map(\.subject.name) == ["Google Chrome", "p20", "p21"])
    }

    @Test func aLimitOfNothingListsNothing() {
        #expect(rows([20: 1], limit: 0).isEmpty)
    }

    @Test func withoutOwnersEveryProcessIsARowWithNothingToDo() {
        let samples = [ProcessSample(pid: 1, name: "a", value: 1), ProcessSample(pid: 2, name: "b", value: 2)]
        let rows = ProcessOwners.none.rows(for: samples, byApp: true, limit: 5, adding: +, rankedBy: { $0 })
        #expect(rows.map(\.subject) == [ProcessSubject(pid: 2, name: "b"), ProcessSubject(pid: 1, name: "a")])
        #expect(rows.allSatisfy { $0.subject.quitTargets.isEmpty && $0.subject.filePath == nil })
    }
}
