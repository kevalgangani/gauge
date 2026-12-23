import SystemKit

@testable import GaugeUI

/// Records what it was asked to do, and does nothing.
@MainActor
final class FakeProcessControl: ProcessControlling {
    enum Call: Equatable {
        case open(String)
        case reveal(String)
        case quit(Int32)
        case forceQuit(Int32)
        case ask(String, count: Int, force: Bool)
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

    func confirmQuit(of name: String, count: Int, force: Bool) -> Bool {
        calls.append(.ask(name, count: count, force: force))
        whileAsking()
        return answer
    }
}
