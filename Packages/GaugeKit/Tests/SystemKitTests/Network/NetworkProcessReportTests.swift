import Foundation
import Testing

@testable import SystemKit

@Suite struct NetworkProcessReportTests {
    @Test func asksForTwoDeltaSamplesOfExternalTraffic() {
        #expect(NetworkProcessReport.executable == "/usr/bin/nettop")
        #expect(
            NetworkProcessReport.arguments == [
                "-P", "-n", "-L", "2", "-J", "bytes_in,bytes_out", "-x", "-t", "external", "-d", "-s", "1",
            ])
    }

    @Test(.enabled(if: !skipHardware))
    func runsWithoutPrivileges() async throws {
        let data = try await NetworkProcessReport.read()
        let text = try #require(String(bytes: data, encoding: .utf8))
        #expect(text.contains("bytes_in,bytes_out"))
    }
}
