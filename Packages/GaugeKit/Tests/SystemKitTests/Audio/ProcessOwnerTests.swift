import Foundation
import Testing

@testable import SystemKit

/// Pins finding the app a helper process belongs to.
struct ProcessOwnerTests {
    @Test func aHelperDeepInsideAnAppBelongsToTheApp() {
        let helper =
            "/Applications/Google Chrome.app/Contents/Frameworks/Google Chrome Framework.framework/Versions/1/"
            + "Helpers/Google Chrome Helper (Aperitif).app/Contents/MacOS/Google Chrome Helper (Aperitif)"
        #expect(ProcessOwner.outermostApp(containing: helper) == "/Applications/Google Chrome.app")
    }

    @Test func aProcessOutsideAnyAppHasNone() {
        let webKit = "/System/Library/Frameworks/WebKit.framework/Versions/A/XPCServices/com.apple.WebKit.GPU.xpc"
        #expect(ProcessOwner.outermostApp(containing: webKit + "/Contents/MacOS/com.apple.WebKit.GPU") == nil)
    }

    @Test func theTestRunnerIsResponsibleForItselfOrItsHost() {
        let me = ProcessInfo.processInfo.processIdentifier
        #expect(ProcessOwner.responsiblePID(for: me) != me)
        #expect(ProcessOwner.executablePath(me)?.isEmpty == false)
    }

    /// The owner of `pid` where `parents` gives each process's parent (`launchd`, 1, for the
    /// others) and `dock` lists the apps with a Dock icon.
    private func owner(
        of pid: pid_t, responsible: pid_t? = nil, dock: Set<pid_t>, parents: [pid_t: pid_t] = [:]
    ) -> pid_t? {
        ProcessOwner.regularAppOwner(
            of: pid, responsible: responsible, isRegularApp: dock.contains, parent: { parents[$0] ?? 1 })
    }

    @Test func soundADockAppPlaysItselfIsItsOwn() {
        #expect(owner(of: 50, dock: [50]) == 50)
        // An editor that started a game, and is held responsible for it, isn't what is heard.
        #expect(owner(of: 50, responsible: 40, dock: [40, 50], parents: [50: 40]) == 50)
    }

    @Test func aBrowserStartedInATerminalOwnsItsHelpers() {
        // The terminal (30) runs a shell (31), which runs the browser (40) and its helper (41).
        let parents: [pid_t: pid_t] = [41: 40, 40: 31, 31: 30]
        #expect(owner(of: 41, responsible: 30, dock: [30, 40], parents: parents) == 40)
    }

    @Test func aServiceLaunchdStartedBelongsToTheResponsibleApp() {
        #expect(owner(of: 60, responsible: 20, dock: [20, 21]) == 20)
        // Or, when that is itself a helper, to the app above it.
        #expect(owner(of: 60, responsible: 22, dock: [20], parents: [22: 20]) == 20)
    }

    @Test func aCommandBelongsToTheNearestAppAboveIt() {
        let parents: [pid_t: pid_t] = [74: 73, 73: 72, 72: 71, 71: 70]
        #expect(owner(of: 74, dock: [70, 71], parents: parents) == 71)
    }

    @Test func daemonsAndMenuBarAppsBelongToNoApp() {
        #expect(owner(of: 80, dock: [20]) == nil)
        #expect(owner(of: 81, responsible: 80, dock: [20], parents: [81: 80]) == nil)
        #expect(owner(of: 80, responsible: 80, dock: [20]) == nil)
    }

    @Test func oddParentsStillEndTheSearch() {
        // Its own parent, a circle, and a parent that can't be read.
        #expect(owner(of: 90, dock: [20], parents: [90: 90]) == nil)
        #expect(owner(of: 90, responsible: 91, dock: [20], parents: [90: 91, 91: 92, 92: 90]) == nil)
        #expect(owner(of: 90, responsible: -1, dock: [20], parents: [90: 0]) == nil)
        // A circle doesn't hide the responsible app.
        #expect(owner(of: 90, responsible: 20, dock: [20], parents: [90: 91, 91: 90]) == 20)
        // launchd is never asked about.
        #expect(owner(of: 90, responsible: 1, dock: [0, 1]) == nil)
    }

    @Test func aChainWithoutEndIsGivenUp() {
        let depth = pid_t(ProcessOwner.parentSearchDepth)
        var looked = 0
        let owner = ProcessOwner.regularAppOwner(
            of: 100, responsible: nil,
            isRegularApp: {
                looked += 1
                return $0 == 100 + depth + 1
            }, parent: { $0 + 1 })
        #expect(owner == nil)
        #expect(looked == ProcessOwner.parentSearchDepth + 1)
        let reached = ProcessOwner.regularAppOwner(
            of: 100, responsible: nil, isRegularApp: { $0 == 100 + depth }, parent: { $0 + 1 })
        #expect(reached == 100 + depth)
    }
}
