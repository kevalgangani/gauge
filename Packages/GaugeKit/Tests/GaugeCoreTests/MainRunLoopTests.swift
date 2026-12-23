import Foundation
import Testing

@testable import GaugeCore

@Suite @MainActor struct MainRunLoopTests {
    @Test func workStartsLaterAndOutsideOfTheTask() async throws {
        var isInATask: Bool?
        MainRunLoop.perform { isInATask = withUnsafeCurrentTask { $0 != nil } }
        #expect(isInATask == nil)
        for _ in 0..<100 where isInATask == nil { try await Task.sleep(for: .milliseconds(10)) }
        #expect(isInATask == false)
    }
}
