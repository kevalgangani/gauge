import GaugeTestSupport
import SwiftUI
import Testing

/// What VoiceOver reads of `view`, from top to bottom.
@MainActor func spoken(_ view: some View) async throws -> [String] {
    try await HostedView(view).elements().map(\.spoken)
}

/// What follows the element `first` in `all`, up to the one before `last`.
func part(_ all: [String], from first: String, to last: String) throws -> [String] {
    let start = try #require(all.firstIndex(of: first), "\(first) is missing in \(all)")
    let end = try #require(all[start...].firstIndex(of: last), "\(last) is missing in \(all)")
    return Array(all[start..<end])
}
