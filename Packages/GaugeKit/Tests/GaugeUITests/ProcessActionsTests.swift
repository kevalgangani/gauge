import AppKit
import SwiftUI
import SystemKit
import Testing

@testable import GaugeUI

/// Records what it was asked to do, and does nothing.
@MainActor
private final class FakeProcessControl: ProcessControlling {
    enum Call: Equatable {
        case open(String)
        case reveal(String)
        case quit(Int32)
        case forceQuit(Int32)
        case ask(String)
    }

    var calls: [Call] = []
    var running: Set<ProcessIdentity>
    var answer = true
    /// What happens on the Mac while the question is open.
    var whileAsking: () -> Void = {}

    init(running: Set<ProcessIdentity>) {
        self.running = running
    }

    func isRunning(_ process: ProcessIdentity) -> Bool { running.contains(process) }
    func openApp(at path: String) { calls.append(.open(path)) }
    func revealInFinder(_ path: String) { calls.append(.reveal(path)) }

    func quit(_ pid: Int32, force: Bool) -> Bool {
        calls.append(force ? .forceQuit(pid) : .quit(pid))
        return true
    }

    func confirmForceQuit(of name: String) -> Bool {
        calls.append(.ask(name))
        whileAsking()
        return answer
    }
}

private let chrome = ProcessIdentity(pid: 10, startedAt: 1_000)
/// Another process that was given Chrome's pid after it exited.
private let reused = ProcessIdentity(pid: 10, startedAt: 2_000)

private func app(
    _ path: String = "/Applications/Google Chrome.app", shows: [ProcessIdentity] = [chrome],
    quits: [ProcessIdentity] = [chrome]
) -> ProcessSubject {
    ProcessSubject(
        id: .app(path: path), name: "Google Chrome", appPath: path, filePath: path, showTargets: shows,
        quitTargets: quits)
}

@Suite @MainActor struct ProcessActionsTests {
    private let control = FakeProcessControl(running: [chrome])
    private var actions: ProcessActions { ProcessActions(control: control) }

    @Test func quitAsksTheAppWithoutAQuestion() {
        actions.perform(.quit, on: app())
        #expect(control.calls == [.quit(10)])
    }

    @Test func showAndShowInFinderUseTheAppsBundle() {
        actions.perform(.show, on: app())
        actions.perform(.showInFinder, on: app())
        #expect(
            control.calls == [.open("/Applications/Google Chrome.app"), .reveal("/Applications/Google Chrome.app")])
    }

    // MARK: - Force Quit

    @Test func forceQuitNamesTheAppAndWaitsForAYes() {
        actions.perform(.forceQuit, on: app())
        #expect(control.calls == [.ask("Google Chrome"), .forceQuit(10)])
    }

    @Test func forceQuitDoesNothingWhenCancelled() {
        control.answer = false
        actions.perform(.forceQuit, on: app())
        #expect(control.calls == [.ask("Google Chrome")])
    }

    @Test func aProtectedRowIsNeverAskedAboutOrQuit() {
        actions.perform(.quit, on: app(quits: []))
        actions.perform(.forceQuit, on: app(quits: []))
        #expect(control.calls.isEmpty)
    }

    // MARK: - Reused pids

    @Test func aReusedPidIsNeverQuit() {
        control.running = [reused]
        actions.perform(.quit, on: app())
        #expect(control.calls.isEmpty)
    }

    /// The question can stay open for minutes, so the check comes after the answer.
    @Test func aPidReusedWhileTheQuestionIsOpenIsNotForceQuit() {
        control.whileAsking = { [control] in control.running = [reused] }
        actions.perform(.forceQuit, on: app())
        #expect(control.calls == [.ask("Google Chrome")])
    }

    @Test func onlyTheProcessesStillRunningAreQuit() {
        let second = ProcessIdentity(pid: 11, startedAt: 1_000)
        actions.perform(.quit, on: app(quits: [second, chrome]))
        #expect(control.calls == [.quit(10)])
    }

    /// Showing an app opens it, which would start one that has quit.
    @Test func anAppThatHasQuitIsNotOpenedAgain() {
        control.running = []
        actions.perform(.show, on: app())
        #expect(control.calls.isEmpty)
    }

    /// The real check, against this test's own process. It only reads.
    @Test func theRealCheckComparesStartTimes() throws {
        let own = try #require(SystemProcessInspector().process(ProcessInfo.processInfo.processIdentifier)).identity
        let real = SystemProcessControl()
        #expect(real.isRunning(own))
        #expect(!real.isRunning(ProcessIdentity(pid: own.pid, startedAt: own.startedAt + 1)))
    }
}

@Suite @MainActor struct ProcessActionMenuTests {
    @Test func anAppWithWindowsOffersEverything() {
        #expect(ProcessAction.offered(for: app()) == [.show, .showInFinder, .quit, .forceQuit])
    }

    @Test func anAppWithoutWindowsCantBeShown() {
        #expect(ProcessAction.offered(for: app(shows: [])) == [.showInFinder, .quit, .forceQuit])
    }

    @Test func aProtectedProcessOffersNoQuitting() {
        #expect(ProcessAction.offered(for: app(quits: [])) == [.show, .showInFinder])
    }

    @Test func aPlainProcessCanBeFoundAndQuit() {
        let node = ProcessSubject(
            id: .process(pid: 10, startedAt: 1_000), name: "node", filePath: "/opt/homebrew/bin/node",
            quitTargets: [chrome])
        #expect(ProcessAction.offered(for: node) == [.showInFinder, .quit, .forceQuit])
    }

    @Test func anUnknownProcessOffersNothing() {
        #expect(ProcessAction.offered(for: ProcessSubject(pid: 10, name: "node")).isEmpty)
    }

    /// Finder doesn't come back after Quit; after Force Quit macOS opens it again.
    @Test func finderCanOnlyBeForceQuit() {
        #expect(ProcessAction.offered(for: app(ProcessAction.finderPath)) == [.show, .showInFinder, .forceQuit])
    }

    @Test func theRowsRenderOneLineEach() {
        func height(_ count: Int32) -> CGFloat {
            let rows = (0..<count).map {
                ProcessListRow(subject: ProcessSubject(pid: 999_000 + $0, name: "p\($0)"), value: Int($0))
            }
            return NSHostingView(rootView: ProcessRows(rows) { "\($0)" }.frame(width: 300)).fittingSize.height
        }
        #expect(height(1) == ProcessRow.rowHeight)
        #expect(height(3) == 3 * ProcessRow.rowHeight + 2 * 8)
    }
}
