import AppKit
import GaugeUI
import SwiftUI

/// An address row: click to copy (it says "Copied" for a moment). While the pointer is
/// over it, the row is highlighted, and after a moment a menu beside the dropdown offers
/// Copy Address, and Refresh when the row can refresh. The same items are in its context
/// menu and VoiceOver actions.
struct CopyableAddressRow: View {
    let label: LocalizedStringResource
    let address: String?
    /// What VoiceOver reads, for example "Public IPv4 address, 203.0.113.7".
    let spokenLabel: String
    var isLoading = false
    /// Looks the address up again; `nil` for a row without Refresh.
    var onRefresh: (() -> Void)?

    @State private var showsCopied = false
    @State private var isHovering = false
    @State private var isMenuVisible = false
    @State private var resetTask: Task<Void, Never>?
    @State private var sideMenu = SideMenuController()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let copiedDuration: Duration = .milliseconds(1_200)
    private static let fadeDuration = 0.1
    /// How far the highlight reaches into the tile's padding.
    private static let highlightOutset: CGFloat = 6

    private var canCopy: Bool { PublicAddressSection.canCopy(address) }
    private var isHighlighted: Bool { isHovering || isMenuVisible }

    var body: some View {
        row
            .foregroundStyle(isHighlighted ? AnyShapeStyle(.white) : AnyShapeStyle(.primary))
            .padding(.horizontal, Self.highlightOutset)
            .padding(.vertical, 2)
            .background {
                if isHighlighted {
                    RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Color.accentColor)
                }
            }
            .padding(.horizontal, -Self.highlightOutset)
            .padding(.vertical, -2)
            .background {
                HoverTracker { hovering, view in
                    withAnimation(reduceMotion ? nil : .easeOut(duration: Self.fadeDuration)) {
                        isHovering = hovering
                    }
                    sideMenu.rowHovered(hovering, anchor: view, items: menuItems)
                }
            }
            .onAppear {
                sideMenu.onVisibilityChange = { visible in isMenuVisible = visible }
            }
            .onDisappear { sideMenu.dismiss() }
            .contextMenu { contextItems }
    }

    @ViewBuilder private var row: some View {
        if isLoading {
            ValueRow(label: label, value: nil, isLoading: true)
        } else if let address, canCopy {
            Button {
                copy(address)
            } label: {
                ValueRow(
                    label: label,
                    value: showsCopied
                        ? String(localized: "Copied", bundle: .module) : PublicAddressSection.wrappable(address),
                    wraps: true
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(spokenLabel)
            .accessibilityHint(Text("Copies the address", bundle: .module))
            .accessibilityAddTraits(.isButton)
            .accessibilityAction(named: Text("Copy Address", bundle: .module)) { copy(address) }
            .accessibilityActions { refreshAction }
        } else {
            ValueRow(label: label, value: nil)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(spokenLabel)
                .accessibilityActions { refreshAction }
        }
    }

    @ViewBuilder private var refreshAction: some View {
        if let onRefresh {
            Button(action: onRefresh) { Text("Refresh", bundle: .module) }
        }
    }

    private var menuItems: [SideMenuItem] {
        let copyItem = SideMenuItem(
            id: "copy", title: String(localized: "Copy Address", bundle: .module), isEnabled: canCopy
        ) { [address] in
            if let address { copy(address) }
        }
        guard let onRefresh else { return [copyItem] }
        let refreshItem = SideMenuItem(
            id: "refresh", title: String(localized: "Refresh", bundle: .module), isEnabled: true
        ) { onRefresh() }
        return [copyItem, refreshItem]
    }

    @ViewBuilder private var contextItems: some View {
        Button {
            if let address { copy(address) }
        } label: {
            Text("Copy Address", bundle: .module)
        }
        .disabled(!canCopy)
        if let onRefresh {
            Button(action: onRefresh) {
                Text("Refresh", bundle: .module)
            }
        }
    }

    private func copy(_ address: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(address, forType: .string)
        showsCopied = true
        resetTask?.cancel()
        resetTask = Task {
            try? await Task.sleep(for: Self.copiedDuration)
            guard !Task.isCancelled else { return }
            showsCopied = false
        }
    }
}
