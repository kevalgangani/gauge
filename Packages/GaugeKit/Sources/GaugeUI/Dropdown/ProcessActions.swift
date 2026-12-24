import AppKit
import GaugeCore
import SystemKit
import os

/// Something a process row's context menu, and VoiceOver, offers.
enum ProcessAction: CaseIterable {
    case show, showInFinder, quit, forceQuit

    /// Finder's bundle. Quit leaves it closed, taking the desktop's icons along, so Gauge
    /// offers only Force Quit, after which macOS opens it again.
    static let finderPath = "/System/Library/CoreServices/Finder.app"

    /// The actions that make sense for `subject`, in menu order.
    static func offered(for subject: ProcessSubject) -> [ProcessAction] {
        allCases.filter { action in
            switch action {
            case .show: subject.appPath != nil && !subject.showTargets.isEmpty
            case .showInFinder: subject.filePath != nil
            case .quit: !subject.quitTargets.isEmpty && subject.appPath != finderPath
            case .forceQuit: !subject.quitTargets.isEmpty
            }
        }
    }

    /// Whether it ends the process; the menu sets these apart.
    var endsProcess: Bool { self == .quit || self == .forceQuit }

    /// The menu item's title for `subject`; one that asks first ends in an ellipsis.
    func title(for subject: ProcessSubject) -> LocalizedStringResource {
        switch self {
        case .quit where subject.quitTargets.count > 1: LocalizedStringResource("Quit…", bundle: .gaugeUI)
        case .forceQuit: LocalizedStringResource("Force Quit…", bundle: .gaugeUI)
        case .show, .showInFinder, .quit: buttonTitle
        }
    }
}

extension ProcessAction {
    /// The title of its button in an open row, which has no ellipsis: Gauge's buttons never do.
    var buttonTitle: LocalizedStringResource {
        switch self {
        case .show: LocalizedStringResource("Show", bundle: .gaugeUI)
        case .showInFinder: LocalizedStringResource("Show in Finder", bundle: .gaugeUI)
        case .quit: LocalizedStringResource("Quit", bundle: .gaugeUI)
        case .forceQuit: LocalizedStringResource("Force Quit", bundle: .gaugeUI)
        }
    }
}

/// What ``ProcessActions`` does to the system; tests pass a fake, so they never quit anything.
@MainActor
protocol ProcessControlling {
    /// Whether `process` still runs: the same pid with the same start time.
    func isRunning(_ process: ProcessIdentity) -> Bool
    /// Brings the app at `path` to the front.
    func openApp(at path: String)
    /// Selects the file at `path` in Finder.
    func revealInFinder(_ path: String)
    /// Asks the process to quit, or ends it at once with `force`. Returns false if macOS refused.
    func quit(_ pid: Int32, force: Bool) -> Bool
    /// Asks the user whether to quit the app or process called `name`, or to force it to with
    /// `force`, which ends `count` processes.
    func confirmQuit(of name: String, count: Int, force: Bool) -> Bool
}

/// Carries out a process row's actions.
///
/// A row can be seconds old when its menu is used, and a question can stay open for longer,
/// so each process is checked again right before anything is done to it. One that has exited,
/// or whose pid now belongs to another process, is left alone.
@MainActor
final class ProcessActions {
    /// Acts on the real system.
    static let shared = ProcessActions(control: SystemProcessControl())

    private let control: any ProcessControlling
    private nonisolated static let logger = Log.logger(category: "ui")

    init(control: any ProcessControlling) {
        self.control = control
    }

    /// Does `action` to what `subject` stands for. Returns whether that is over: it was told to end, or
    /// had already ended. False when the user said no.
    @discardableResult
    func perform(_ action: ProcessAction, on subject: ProcessSubject) -> Bool {
        switch action {
        case .show:
            // Only while it runs: opening it would start it again.
            if let path = subject.appPath, subject.showTargets.contains(where: control.isRunning) {
                control.openApp(at: path)
            }
            return false
        case .showInFinder:
            if let path = subject.filePath { control.revealInFinder(path) }
            return false
        case .quit: return quit(subject, force: false)
        case .forceQuit: return quit(subject, force: true)
        }
    }

    /// Asks first when work would be lost, and when a single click would end several processes.
    private func quit(_ subject: ProcessSubject, force: Bool) -> Bool {
        let count = subject.quitTargets.count(where: control.isRunning)
        guard count > 0 else { return true }
        if force || count > 1 {
            guard control.confirmQuit(of: subject.name, count: count, force: force) else { return false }
        }
        for process in subject.quitTargets where control.isRunning(process) {
            if !control.quit(process.pid, force: force) {
                Self.logger.error("Couldn't quit pid \(process.pid)")
            }
        }
        return true
    }
}

/// Acts through `NSRunningApplication`, `NSWorkspace` and signals.
struct SystemProcessControl: ProcessControlling {
    private let inspector = SystemProcessInspector()

    func isRunning(_ process: ProcessIdentity) -> Bool {
        inspector.process(process.pid)?.identity == process
    }

    /// Opens the app as clicking its Dock icon does, so a minimized window comes back too.
    func openApp(at path: String) {
        let url = URL(filePath: path, directoryHint: .isDirectory)
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            if let error {
                Log.logger(category: "ui").error("Couldn't show an app: \(String(describing: error))")
            }
        }
    }

    func revealInFinder(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: path)])
    }

    /// An app gets to save its documents or refuse. A plain process gets a signal, and so does
    /// a background-only helper, which macOS lists as an app but which may not answer as one.
    func quit(_ pid: Int32, force: Bool) -> Bool {
        guard let app = NSRunningApplication(processIdentifier: pid), app.activationPolicy != .prohibited else {
            return Processes.end(pid, force: force)
        }
        return force ? app.forceTerminate() : app.terminate()
    }

    func confirmQuit(of name: String, count: Int, force: Bool) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText =
            force
            ? String(localized: "Do you want to force “\(name)” to quit?", bundle: .module)
            : String(localized: "Do you want to quit “\(name)”?", bundle: .module)
        alert.informativeText = Self.consequence(count: count, force: force)
        let quit = alert.addButton(
            withTitle: force
                ? String(localized: "Force Quit", bundle: .module) : String(localized: "Quit", bundle: .module))
        quit.hasDestructiveAction = true
        // Not on Return: the button that can lose work takes a deliberate click.
        quit.keyEquivalent = ""
        alert.addButton(withTitle: String(localized: "Cancel", bundle: .module)).keyEquivalent = "\u{1b}"
        // Above the open dropdown, whose popover floats over ordinary alerts.
        alert.layout()
        alert.window.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        NSApp.activate()
        return alert.runModal() == .alertFirstButtonReturn
    }

    /// What quitting `count` processes does, for the question's small print.
    static func consequence(count: Int, force: Bool) -> String {
        guard count > 1 else { return String(localized: "You will lose any unsaved changes.", bundle: .module) }
        // Both sentences in one text: not every language puts a space between two.
        return force
            ? String(
                localized: "This ends \(count) separate processes. You will lose any unsaved changes.",
                bundle: .module)
            : String(localized: "This ends \(count) separate processes.", bundle: .module)
    }
}
