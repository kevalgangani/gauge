import AppKit
import GaugeTestSupport
import SwiftUI
import Testing

@testable import GaugeUI

/// Pins when macOS is asked for the permission to show notifications (when an alert is turned
/// on, never otherwise) and what Settings says about the answer.
@Suite(.survivesRunLoopStops) @MainActor struct AlertPermissionTests {
    private let provider = FakePermissionProvider()

    @Test func readingThePermissionNeverAsks() async {
        let permission = AlertPermission(provider: provider)
        #expect(provider.requestCount == 0)
        #expect(permission.problem == nil)
        await permission.refresh()
        #expect(provider.requestCount == 0)
        #expect(permission.problem == .notAsked)
    }

    @Test func allowingLeavesNoProblem() async {
        provider.answer = .allowed
        let permission = AlertPermission(provider: provider)
        await permission.ask()
        #expect(provider.requestCount == 1)
        #expect(permission.problem == nil)
        // Turning on another alert has nothing to ask.
        await permission.ask()
        #expect(provider.requestCount == 1)
    }

    @Test func refusingIsAProblemUntilTheUserChangesIt() async {
        provider.answer = .refused
        let permission = AlertPermission(provider: provider)
        await permission.ask()
        #expect(permission.problem == .refused)
        // macOS asks once only.
        await permission.ask()
        #expect(provider.requestCount == 1)
        #expect(permission.problem == .refused)

        permission.openSystemSettings()
        #expect(provider.openCount == 1)
        provider.status = .allowed
        await permission.refresh()
        #expect(permission.problem == nil)
    }

    // MARK: - The row

    @Test func turningTheSwitchOnAsksAndTurningItOffDoesNot() async throws {
        let model = SwitchModel()
        let permission = AlertPermission(provider: provider)
        let window = host(model, permission)
        #expect(provider.requestCount == 0)
        let toggle = try #require(window.contentView?.firstSubview(of: NSSwitch.self))

        toggle.performClick(nil)
        #expect(model.isOn)
        #expect(await waitUntil { provider.requestCount == 1 })

        toggle.performClick(nil)
        #expect(!model.isOn)
        try await Task.sleep(for: .milliseconds(50))
        #expect(provider.requestCount == 1)
    }

    /// The row is taller by its explanation while the alert is on and can't be shown.
    @Test func theRowSaysWhenNotificationsAreRefused() async {
        let model = SwitchModel()
        model.isOn = true
        let permission = AlertPermission(provider: provider)
        let window = host(model, permission)
        provider.status = .allowed
        await permission.refresh()
        window.contentView?.layoutSubtreeIfNeeded()
        let allowed = window.contentView?.fittingSize.height ?? 0
        provider.status = .refused
        await permission.refresh()
        #expect(await waitUntil { (window.contentView?.fittingSize.height ?? 0) > allowed })
        model.isOn = false
        #expect(await waitUntil { (window.contentView?.fittingSize.height ?? 0) <= allowed })
    }

    /// Waits up to five seconds for `condition` to hold.
    private func waitUntil(_ condition: () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(5)
        while !condition() {
            guard ContinuousClock.now < deadline else { return false }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return true
    }

    private func host(_ model: SwitchModel, _ permission: AlertPermission) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 200), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: RowHost(model: model).environment(permission))
        window.contentView?.layoutSubtreeIfNeeded()
        return window
    }
}

@MainActor @Observable
private final class SwitchModel {
    var isOn = false
}

private struct RowHost: View {
    @Bindable var model: SwitchModel

    var body: some View {
        VStack { NotifyMeRow(isOn: $model.isOn, hasLimit: true) }
            .toggleStyle(.switch)
    }
}

/// Answers as told, without macOS.
@MainActor
private final class FakePermissionProvider: AlertPermissionProviding {
    var status = AlertPermissionStatus.notAsked
    /// What the user answers when asked.
    var answer = AlertPermissionStatus.allowed
    private(set) var requestCount = 0
    private(set) var openCount = 0

    func permissionStatus() async -> AlertPermissionStatus { status }
    func requestPermission() async -> AlertPermissionStatus {
        requestCount += 1
        status = answer
        return answer
    }
    func openNotificationSettings() { openCount += 1 }
}

extension NSView {
    /// The first view of type `type` below this one.
    fileprivate func firstSubview<T: NSView>(of type: T.Type) -> T? {
        for view in subviews {
            if let match = view as? T ?? view.firstSubview(of: type) { return match }
        }
        return nil
    }
}
