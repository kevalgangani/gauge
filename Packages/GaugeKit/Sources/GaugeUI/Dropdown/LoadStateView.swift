import GaugeCore
import SwiftUI

extension LoadState {
    /// The text to show for `value`: the value itself, or else nothing while loading and "—" after a
    /// read failed.
    public func text(_ value: String?) -> String {
        value ?? (self == .loading ? "" : ValueRow.displayText(nil))
    }
}

/// A section's content once there is some: a spinner while loading, "—" when it can't be read.
public struct LoadStateView<Content: View>: View {
    private let state: LoadState
    private let minHeight: CGFloat?
    private let content: Content

    /// Creates the view.
    ///
    /// - Parameters:
    ///   - state: Whether there is something to show.
    ///   - minHeight: The room the spinner keeps, so the dropdown doesn't jump when rows arrive.
    ///   - content: What to show when `state` is `ready`.
    public init(_ state: LoadState, minHeight: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        self.state = state
        self.minHeight = minHeight
        self.content = content()
    }

    /// Creates the view for content that stays when a read fails, such as rows that then say "—" or a
    /// graph that is dimmed: only the spinner takes its place.
    public init(loading state: LoadState, minHeight: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        self.init(state == .loading ? .loading : .ready, minHeight: minHeight, content: content)
    }

    /// The content, or what stands in for it.
    public var body: some View {
        switch state {
        case .loading: LoadingIndicator().frame(maxWidth: .infinity, minHeight: minHeight)
        case .unavailable:
            SpokenValue(nil).foregroundStyle(.secondary)
        case .ready: content
        }
    }
}
