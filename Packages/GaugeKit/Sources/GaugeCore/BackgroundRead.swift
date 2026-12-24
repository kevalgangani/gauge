/// Runs a read that blocks on a background thread, so the main actor stays responsive, and returns what it
/// gave or threw.
public func readInBackground<Value: Sendable>(
    _ read: @escaping @Sendable () throws -> Value
) async -> Result<Value, any Error> {
    await Task.detached(priority: .utility) { Result { try read() } }.value
}
