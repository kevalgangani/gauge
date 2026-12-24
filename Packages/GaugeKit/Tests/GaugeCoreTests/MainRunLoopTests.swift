import Foundation
import GaugeTestSupport
import Testing

@testable import GaugeCore

@Suite @MainActor struct MainRunLoopTests {
    @Test func workStartsLaterAndOutsideOfTheTask() async throws {
        var isInATask: Bool?
        MainRunLoop.perform { isInATask = withUnsafeCurrentTask { $0 != nil } }
        #expect(isInATask == nil)
        _ = await waitUntil { isInATask != nil }
        #expect(isInATask == false)
    }
}
