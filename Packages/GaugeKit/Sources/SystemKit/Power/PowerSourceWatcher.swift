import Foundation
import IOKit.ps

/// Tells when the Mac is plugged in or unplugged and when the battery's level changes.
///
/// Event-driven, never polled: macOS reports each change on the main run loop. Read the new
/// state with ``PowerSources/internalBattery()``.
@MainActor
public final class PowerSourceWatcher {
    /// What the C callback reaches through its context pointer.
    private final class Handler {
        let onChange: @MainActor () -> Void

        init(onChange: @escaping @MainActor () -> Void) {
            self.onChange = onChange
        }
    }

    private let handler: Handler
    private var source: CFRunLoopSource?

    /// Starts watching; `nil` when macOS can't report changes.
    public init?(onChange: @escaping @MainActor () -> Void) {
        handler = Handler(onChange: onChange)
        let callback: IOPowerSourceCallbackType = { context in
            guard let context else { return }
            let handler = Unmanaged<Handler>.fromOpaque(context).takeUnretainedValue()
            // The source is only ever on the main run loop.
            MainActor.assumeIsolated { handler.onChange() }
        }
        let context = Unmanaged.passUnretained(handler).toOpaque()
        guard let source = IOPSNotificationCreateRunLoopSource(callback, context)?.takeRetainedValue() else {
            return nil
        }
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        self.source = source
    }

    /// Stops watching; `onChange` isn't called again.
    public func cancel() {
        if let source { CFRunLoopSourceInvalidate(source) }
        source = nil
    }

    isolated deinit { cancel() }
}
