/// The Mac's model identifier, such as `Mac16,5`.
public enum HardwareModel {
    /// The value of the `hw.model` sysctl, or `nil` if it can't be read.
    public static func identifier() -> String? {
        guard let model = Sysctl.string("hw.model"), !model.isEmpty else { return nil }
        return model
    }
}
