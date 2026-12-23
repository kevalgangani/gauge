import ApplicationServices
import CoreGraphics

/// An app or one of its windows, as Accessibility knows it.
///
/// Every function here sends the app a message and waits for the answer, up to ``patience``, so
/// none may be called on the main thread. ``AppProbe`` calls them on a thread kept for the app.
struct AccessibilityElement: @unchecked Sendable, Hashable {
    let raw: AXUIElement

    /// How long to wait for an app, in seconds. One that is only busy answers well within it;
    /// for one that hangs, it is how often its thread is free to look whether it still matters.
    static let patience: Float = 1

    init(_ raw: AXUIElement) {
        self.raw = raw
        AXUIElementSetMessagingTimeout(raw, Self.patience)
    }

    /// The app with the process `pid`.
    init(app pid: pid_t) {
        self.init(AXUIElementCreateApplication(pid))
    }

    /// The answer to a question: what it is, that there is none, or that the app didn't answer.
    enum Answer<Value> {
        case value(Value)
        case none
        case noAnswer

        var value: Value? { if case .value(let value) = self { value } else { nil } }
    }

    // MARK: - Asking

    func attribute(_ name: String) -> Answer<CFTypeRef> {
        var value: CFTypeRef?
        switch AXUIElementCopyAttributeValue(raw, name as CFString, &value) {
        case .success: return value.map(Answer.value) ?? .none
        case .cannotComplete, .notImplemented: return .noAnswer
        default: return .none
        }
    }

    func element(_ name: String) -> Answer<AccessibilityElement> {
        switch attribute(name) {
        case .value(let value):
            guard CFGetTypeID(value) == AXUIElementGetTypeID() else { return .none }
            return .value(AccessibilityElement(unsafeDowncast(value, to: AXUIElement.self)))
        case .none: return .none
        case .noAnswer: return .noAnswer
        }
    }

    /// Several attributes with one message; those the element doesn't have are left out. Nil when
    /// the app didn't answer or the element has gone.
    func attributes(_ names: [String]) -> [String: AnyObject]? {
        var values: CFArray?
        guard AXUIElementCopyMultipleAttributeValues(raw, names as CFArray, [], &values) == .success,
            let list = values as? [AnyObject], list.count == names.count
        else { return nil }
        let present = zip(names, list).filter { _, value in
            // A missing attribute comes back as an error wrapped in a value.
            CFGetTypeID(value) != AXValueGetTypeID()
                || AXValueGetType(unsafeDowncast(value, to: AXValue.self)) != .axError
        }
        return Dictionary(uniqueKeysWithValues: present.map { ($0, $1) })
    }

    /// The window server's number for this window; nil when macOS or the app can't say.
    var windowID: CGWindowID? {
        var id: CGWindowID = 0
        guard Self.getWindow?(raw, &id) == .success, id != 0 else { return nil }
        return id
    }

    // MARK: - Telling

    func set(_ name: String, to value: Bool) -> AXError {
        AXUIElementSetAttributeValue(raw, name as CFString, value ? kCFBooleanTrue : kCFBooleanFalse)
    }

    func perform(_ action: String) -> AXError {
        AXUIElementPerformAction(raw, action as CFString)
    }

    // The type isn't imported as Hashable, but Core Foundation compares elements by what they name.
    static func == (first: Self, second: Self) -> Bool { CFEqual(first.raw, second.raw) }

    func hash(into hasher: inout Hasher) { hasher.combine(CFHash(raw)) }

    private typealias GetWindow = @convention(c) (AXUIElement, UnsafeMutablePointer<CGWindowID>) -> AXError
    private static let getWindow = WindowServer.function("_AXUIElementGetWindow", as: GetWindow.self)
}

/// Accessibility names that have no constant in the SDK, or one that reads badly in Swift.
enum AccessibilityName {
    static let fullscreen = "AXFullScreen"
}

extension WindowFacts {
    static let attributes = [
        kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXMinimizedAttribute,
        AccessibilityName.fullscreen, kAXPositionAttribute, kAXSizeAttribute, kAXCloseButtonAttribute,
        kAXMinimizeButtonAttribute,
    ]

    /// The facts out of a window's ``attributes``.
    init(id: CGWindowID, attributes: [String: AnyObject], canMinimize: Bool) {
        self.id = id
        self.canMinimize = canMinimize
        kind = Kind(role: attributes[kAXRoleAttribute] as? String, subrole: attributes[kAXSubroleAttribute] as? String)
        title = attributes[kAXTitleAttribute] as? String ?? ""
        isMinimized = attributes[kAXMinimizedAttribute] as? Bool ?? false
        isFullscreen = attributes[AccessibilityName.fullscreen] as? Bool ?? false
        hasCloseButton = attributes[kAXCloseButtonAttribute] != nil
        if let origin = attributes[kAXPositionAttribute].flatMap({ Self.point($0) }),
            let size = attributes[kAXSizeAttribute].flatMap({ Self.size($0) })
        {
            frame = CGRect(origin: origin, size: size)
        }
    }

    private static func point(_ value: AnyObject) -> CGPoint? {
        guard CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var point = CGPoint.zero
        return AXValueGetValue(unsafeDowncast(value, to: AXValue.self), .cgPoint, &point) ? point : nil
    }

    private static func size(_ value: AnyObject) -> CGSize? {
        guard CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        var size = CGSize.zero
        return AXValueGetValue(unsafeDowncast(value, to: AXValue.self), .cgSize, &size) ? size : nil
    }
}

extension WindowFacts.Kind {
    /// The kind a window with this role and subrole is.
    init(role: String?, subrole: String?) {
        guard role == kAXWindowRole || role == nil else {
            self = .other
            return
        }
        switch subrole {
        case kAXStandardWindowSubrole: self = .standard
        case kAXDialogSubrole: self = .dialog
        case kAXFloatingWindowSubrole, kAXSystemFloatingWindowSubrole: self = .floating
        case nil, "", kAXUnknownSubrole: self = .unknown
        default: self = .other
        }
    }
}
