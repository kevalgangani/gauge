import AppKit

/// Takes events as the app does: one by one, each in an autorelease pool of its own.
///
/// All tests run within one turn of `NSApplication.run`, whose pool is emptied only after the last one. What AppKit
/// leaves in it for an event, such as the pointer coming into a window, stays until then, and with it the views.
@MainActor
final class AppEventLoop {
    private var isRunning = true

    /// Runs `body` while events are taken so.
    static func run(_ body: @MainActor () async throws -> Void) async rethrows {
        let loop = AppEventLoop()
        await loop.start()
        defer { loop.stop() }
        try await body()
    }

    /// Returns once it takes them. It begins in a timer: in a block of the main queue, that queue would wait for it.
    private func start() async {
        await withCheckedContinuation { started in
            let timer = Timer(timeInterval: 0, repeats: false) { _ in
                MainActor.assumeIsolated {
                    DispatchQueue.main.async { started.resume() }
                    self.takeEvents()
                }
            }
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    private func takeEvents() {
        while isRunning {
            autoreleasepool {
                let event = NSApp.nextEvent(matching: .any, until: .distantFuture, inMode: .default, dequeue: true)
                if let event { NSApp.sendEvent(event) }
            }
        }
    }

    /// Ends it with an event that says nothing, as it waits for one.
    private func stop() {
        isRunning = false
        let event = NSEvent.otherEvent(
            with: .applicationDefined, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
            subtype: 0, data1: 0, data2: 0)
        if let event { NSApp.postEvent(event, atStart: false) }
    }
}
