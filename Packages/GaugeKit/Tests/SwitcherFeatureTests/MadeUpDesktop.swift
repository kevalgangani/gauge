import CoreGraphics
import Foundation

@testable import SwitcherFeature

/// A desktop made up for a test: apps and windows on one or two displays with their own Spaces.
///
/// The left display shows Space 1 and also has 2 and the fullscreen Space 3; the right one, when
/// there is one, shows 10.
struct MadeUpDesktop {
    static let left = CGRect(x: 0, y: 0, width: 1600, height: 1000)
    static let right = CGRect(x: 1600, y: 0, width: 1200, height: 800)

    var survey = WindowSurvey()
    private var spaces: [CGWindowID: [UInt64]] = [:]

    init(displays: Int = 1) {
        survey.displays = Array([Self.left, Self.right].prefix(displays))
        func space(_ id: Int, _ type: Int = 0) -> [String: Any] { ["id64": NSNumber(value: id), "type": type] }
        let described: [[String: Any]] = [
            ["Display Identifier": "L", "Current Space": space(1), "Spaces": [space(1), space(2), space(3, 4)]],
            ["Display Identifier": "R", "Current Space": space(10), "Spaces": [space(10)]],
        ]
        survey.topology = SpaceTopology(managedDisplaySpaces: Array(described.prefix(displays)))
    }

    /// Adds an app that has answered, though it has no window yet.
    @discardableResult
    mutating func app(_ name: String, _ pid: pid_t, bundleID: String? = "", isHidden: Bool = false) -> RunningApp {
        let id = bundleID == "" ? "com.example.\(name.lowercased())" : bundleID
        let app = RunningApp(pid: pid, bundleID: id, name: name, isHidden: isHidden)
        survey.apps.append(app)
        survey.reports[pid] = AppReport(hasAnswered: true)
        return app
    }

    /// Adds a window behind those there are, as macOS lists it and as its app describes it.
    mutating func window(
        _ id: CGWindowID, of pid: pid_t, _ title: String? = nil, kind: WindowFacts.Kind = .standard,
        frame: CGRect = CGRect(x: 100, y: 100, width: 800, height: 600), space: UInt64 = 1, level: Int = 0,
        change: (inout WindowFacts) -> Void = { _ in }
    ) {
        var facts = WindowFacts(id: id, kind: kind, title: title ?? "Window \(id)", frame: frame)
        change(&facts)
        survey.reports[pid, default: AppReport(hasAnswered: true)].windows[id] = facts
        let isHidden = survey.apps.first { $0.pid == pid }?.isHidden ?? false
        surface(
            id, of: pid, title, frame: frame, space: space, level: level,
            isOnScreen: [1, 10].contains(space) && !facts.isMinimized && !isHidden)
    }

    /// Adds a surface that only macOS's own list has.
    mutating func surface(
        _ id: CGWindowID, of pid: pid_t, _ name: String? = nil,
        frame: CGRect = CGRect(x: 100, y: 100, width: 800, height: 600), space: UInt64? = 1, level: Int = 0,
        opacity: Double = 1, isOnScreen: Bool = true
    ) {
        survey.surfaces.append(
            Surface(
                id: id, pid: pid, level: level, frame: frame, opacity: opacity, isOnScreen: isOnScreen, name: name))
        place(id, on: space.map { [$0] } ?? [])
    }

    mutating func place(_ id: CGWindowID, on spaces: [UInt64]) {
        self.spaces[id] = spaces
        let places = self.spaces
        survey.spaces = { places[$0] }
    }

    var listed: [CGWindowID] { survey.windows().map(\.id) }

    func builder(
        front: pid_t?, focused: CGWindowID? = nil, used: [CGWindowID] = [], usedApps: [pid_t] = [],
        display: CGRect? = nil, _ change: (inout ListOptions) -> Void = { _ in }
    ) -> ListBuilder {
        var options = ListOptions()
        change(&options)
        var order = UseOrder()
        for window in used.reversed() { order.use(window: window) }
        for app in usedApps.reversed() { order.use(app: app) }
        return ListBuilder(
            survey: survey, options: options, order: order, frontApp: front, focused: focused, panelDisplay: display)
    }
}

extension SwitcherList {
    /// The entries as numbers: a window's own, or an app's process with a minus sign.
    var numbers: [Int] { entries.map(\.number) }
}

extension SwitcherEntry {
    var number: Int {
        switch id {
        case .window(let id): Int(id)
        case .app(let pid): -Int(pid)
        }
    }
}
