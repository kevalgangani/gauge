import SwiftUI

extension View {
    /// Draws a faint rounded background while the pointer is over the view, for things to click that
    /// have no border of their own. It works while another app is in front, as it is when a dropdown
    /// opens.
    public func highlightsOnHover(cornerRadius: CGFloat = 7) -> some View {
        modifier(HoverHighlight(cornerRadius: cornerRadius))
    }
}

private struct HoverHighlight: ViewModifier {
    let cornerRadius: CGFloat
    @State private var isHovering = false

    func body(content: Content) -> some View {
        content
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(.primary.opacity(isHovering ? 0.07 : 0))
            }
            .background { HoverTracker { hovering, _ in isHovering = hovering } }
    }
}

/// How far the background of a row reaches past its text, into the dropdown's inset. The text keeps
/// its place, so rows with and without a background line up.
public enum RowOutset {
    /// Past the text at each side.
    public static let horizontal: CGFloat = 8
    /// Past the text above and below.
    public static let vertical: CGFloat = 3
}
