import Testing

@testable import NetworkFeature

/// Waits until `condition` holds, two seconds at most.
@MainActor private func eventually(_ condition: () -> Bool) async throws -> Bool {
    for _ in 0..<400 where !condition() { try await Task.sleep(for: .milliseconds(5)) }
    return condition()
}

/// The picture of the dropdown in Settings reads the processes once.
@Suite @MainActor struct NetworkProcessOnceTests {
    @Test func readOnceItStopsAfterOneList() async throws {
        let reader = FakeProcessReader()
        let model = NetworkProcessModel(reader: reader, pause: .milliseconds(5))
        model.reading.openPreview()
        model.open()
        #expect(try await eventually { !model.isSampling })
        #expect(reader.readCount == 1)
        // Asked again on a later tick or an option of something else, it keeps the list.
        model.open()
        #expect(!model.isSampling)
        model.reading.readAgain()
        model.open()
        #expect(try await eventually { !model.isSampling && reader.readCount == 2 })
        // An open dropdown stays live.
        model.reading.openDetail()
        model.open()
        #expect(try await eventually { reader.readCount >= 4 })
        model.close()
    }
}
