import ApplicationServices
import CoreGraphics
import Dispatch

/// What an app says of all its windows on the Spaces showing.
struct AppScan: Equatable, Sendable {
    var windows: [WindowFacts] = []
    var focused: CGWindowID?
}

/// Something an app announced.
enum AppEvent: Equatable, Sendable {
    case focusChanged
    case windowOpened(AccessibilityElement)
    case windowClosed(CGWindowID)
    /// Minimised, or taken out of the Dock.
    case windowMinimized(AccessibilityElement)
    case windowRenamed(CGWindowID)
}

/// Asks one app about its windows. ``AppProbe`` is the real one; tests use a fake.
protocol AppProbing: Sendable {
    /// Asks the app to announce changes, and what windows it has. Nil when it doesn't answer.
    func attach() async -> AppScan?
    /// Asks what windows it has. Nil when it doesn't answer.
    func scan() async -> AppScan?
    /// Asks which window has focus, and what that window is.
    func focus() async -> AppScan?
    /// Asks about a window that was announced, known or not.
    func adopt(_ window: AccessibilityElement) async -> WindowFacts?
    /// Asks about one known window again.
    func facts(of window: CGWindowID) async -> WindowFacts?
    /// Forgets a window that closed.
    func forget(_ window: CGWindowID) async
    /// Stops the announcements.
    func detach() async
}

/// Asks one app about its windows through Accessibility.
///
/// An app that hangs keeps whoever asks waiting, so each has a thread of its own: this actor runs
/// on its own dispatch queue instead of the shared threads, and nothing else ever waits for it.
actor AppProbe: AppProbing {
    private nonisolated let queue: DispatchSerialQueue
    nonisolated var unownedExecutor: UnownedSerialExecutor { queue.asUnownedSerialExecutor() }

    let pid: pid_t
    let app: AccessibilityElement
    private(set) var elements: [CGWindowID: AccessibilityElement] = [:]
    /// The windows whose own announcements were asked for. One can be known before the app could
    /// be asked for any, or while it was too busy to answer.
    private var announced: Set<CGWindowID> = []
    private var observer: AXObserver?

    /// What to be told about by the app, and by each of its windows.
    private static let appAnnouncements = [
        kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification, kAXWindowCreatedNotification,
        kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification,
    ]
    private static let windowAnnouncements = [kAXUIElementDestroyedNotification, kAXTitleChangedNotification]

    init(pid: pid_t) {
        self.pid = pid
        queue = DispatchSerialQueue(label: "io.github.gauge.switcher.app-\(pid)", qos: .userInitiated)
        app = AccessibilityElement(app: pid)
    }

    // MARK: - Announcements

    func attach() -> AppScan? {
        if observer == nil {
            var created: AXObserver?
            guard AXObserverCreate(pid, Self.announce, &created) == .success, let created else { return nil }
            for name in Self.appAnnouncements {
                let result = AXObserverAddNotification(created, app.raw, name as CFString, tag(window: nil))
                // An app still starting up answers nothing yet; the caller tries again. One that
                // doesn't know a kind of announcement just never makes it.
                if result == .cannotComplete || result == .notImplemented { return nil }
            }
            CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .commonModes)
            observer = created
        }
        for window in elements.keys { askForAnnouncements(of: window) }
        return scan()
    }

    func detach() {
        elements = [:]
        announced = []
        guard let ended = observer else { return }
        observer = nil
        // On the main thread, where an announcement may be arriving right now: the observer has to
        // outlast it. Invalidating the source ends them all without asking the app, which may be
        // hanging or gone.
        nonisolated(unsafe) let observer = ended
        DispatchQueue.main.async { CFRunLoopSourceInvalidate(AXObserverGetRunLoopSource(observer)) }
    }

    /// Asks the app to announce what happens to `window`, unless it was asked already.
    private func askForAnnouncements(of window: CGWindowID) {
        guard let observer, let element = elements[window], !announced.contains(window) else { return }
        let results = Self.windowAnnouncements.map {
            AXObserverAddNotification(observer, element.raw, $0 as CFString, tag(window: window))
        }
        // Without an answer it is tried again the next time the window is seen.
        if !results.contains(.cannotComplete) { announced.insert(window) }
    }

    /// Runs on the main thread for each announcement, and only passes it on.
    private static let announce: AXObserverCallback = { _, element, name, tag in
        let element = AccessibilityElement(element)
        let name = name as String
        let tag = UInt64(UInt(bitPattern: tag))
        let window = CGWindowID(truncatingIfNeeded: tag)
        MainActor.assumeIsolated {
            guard let event = event(name, element: element, window: window == 0 ? nil : window) else { return }
            AppWatcher.deliver(event, from: pid_t(truncatingIfNeeded: tag >> 32))
        }
    }

    /// What goes along with each announcement: whose it is, so no answer is needed from the app
    /// to find out. The process is in the upper half and the window in the lower.
    private func tag(window: CGWindowID?) -> UnsafeMutableRawPointer? {
        UnsafeMutableRawPointer(bitPattern: UInt(UInt64(UInt32(bitPattern: pid)) << 32 | UInt64(window ?? 0)))
    }

    private static func event(_ name: String, element: AccessibilityElement, window: CGWindowID?) -> AppEvent? {
        switch name {
        case kAXFocusedWindowChangedNotification, kAXMainWindowChangedNotification: .focusChanged
        case kAXWindowCreatedNotification: .windowOpened(element)
        case kAXWindowMiniaturizedNotification, kAXWindowDeminiaturizedNotification: .windowMinimized(element)
        case kAXUIElementDestroyedNotification: window.map(AppEvent.windowClosed)
        case kAXTitleChangedNotification: window.map(AppEvent.windowRenamed)
        default: nil
        }
    }

    // MARK: - Asking

    func scan() -> AppScan? {
        let list: [AccessibilityElement]
        switch app.attribute(kAXWindowsAttribute) {
        case .value(let value): list = (value as? [AXUIElement] ?? []).map(AccessibilityElement.init)
        case .none: list = []
        case .noAnswer: return nil
        }
        let windows = list.compactMap(adopt)
        return AppScan(windows: windows, focused: app.element(kAXFocusedWindowAttribute).value?.windowID)
    }

    func focus() -> AppScan? {
        switch app.element(kAXFocusedWindowAttribute) {
        case .value(let window):
            let facts = adopt(window)
            return AppScan(windows: facts.map { [$0] } ?? [], focused: facts?.id)
        case .none: return AppScan()
        case .noAnswer: return nil
        }
    }

    func adopt(_ window: AccessibilityElement) -> WindowFacts? {
        guard let id = window.windowID else { return nil }
        elements[id] = window
        askForAnnouncements(of: id)
        return facts(of: id)
    }

    func facts(of window: CGWindowID) -> WindowFacts? {
        guard let element = elements[window], let attributes = element.attributes(WindowFacts.attributes) else {
            return nil
        }
        // Every titled window has the button; whether it works is a question of its own, and
        // only matters for dialogs.
        var canMinimize = false
        if attributes[kAXSubroleAttribute] as? String == kAXDialogSubrole,
            let button = attributes[kAXMinimizeButtonAttribute], CFGetTypeID(button) == AXUIElementGetTypeID()
        {
            let button = AccessibilityElement(unsafeDowncast(button, to: AXUIElement.self))
            canMinimize = button.attribute(kAXEnabledAttribute).value as? Bool ?? false
        }
        return WindowFacts(id: window, attributes: attributes, canMinimize: canMinimize)
    }

    func forget(_ window: CGWindowID) {
        elements[window] = nil
        announced.remove(window)
    }
}
