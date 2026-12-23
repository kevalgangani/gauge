import SwiftUI

/// Two short readings side by side, such as this session's downloads and uploads, each a
/// ``ValueRow`` in half the width.
public struct PairRow: View {
    /// A reading's label and value.
    public typealias Reading = (LocalizedStringResource, String?)

    private let first: Reading
    private let second: Reading

    /// Creates a row from two labels with their values; a `nil` value shows "—".
    public init(_ first: Reading, _ second: Reading) {
        self.first = first
        self.second = second
    }

    /// The row.
    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 18) {
            ValueRow(label: first.0, value: first.1).frame(maxWidth: .infinity)
            ValueRow(label: second.0, value: second.1).frame(maxWidth: .infinity)
        }
    }
}
