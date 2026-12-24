import GaugeCore
import SwiftUI

/// One module of the Combined dropdown: its overview, with its name beside the ring.
///
/// The name opens the block to what the module adds there (``Feature/combinedDetail``) and a button that
/// leads to its whole dropdown. One block is open at a time (`\.disclosureSelection`). The name of a
/// module that adds nothing leads to its dropdown at once.
public struct CombinedBlock: View {
    private let feature: any Feature
    private let openModule: @MainActor () -> Void
    @Environment(\.disclosureSelection) private var selection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    /// The value beside the name of a module without an overview.
    @State private var headline: String?

    /// Creates the block of `feature`.
    ///
    /// - Parameter openModule: Shows the module's own dropdown in place of the Combined one.
    public init(_ feature: any Feature, openModule: @escaping @MainActor () -> Void) {
        self.feature = feature
        self.openModule = openModule
    }

    /// The block's id among the rows of the dropdown; see ``DisclosureSelection``.
    public static func id(of featureID: FeatureID) -> String { "module:\(featureID.rawValue)" }

    private var id: String { Self.id(of: feature.featureID) }

    /// The block.
    public var body: some View {
        let detail = selection == nil ? nil : feature.combinedDetail
        let isOpen = detail != nil && selection?.openID == id
        let press = detail == nil ? openModule : toggle
        VStack(spacing: 0) {
            summary(
                CombinedBlockName(
                    feature: feature, value: headline, isOpen: detail == nil ? nil : isOpen, press: press)
            )
            .frame(maxWidth: .infinity, alignment: .leading)
            // Always there and clipped, so the detail slides out from under the overview.
            VStack(spacing: 0) {
                if isOpen, let detail {
                    opened(detail).padding(.top, 12).transition(.move(edge: .top))
                }
            }
            .clipped()
        }
        .padding(.vertical, 11)
        .background {
            Rectangle()
                .fill(.quinary)
                .padding(.horizontal, -DropdownContainer<EmptyView, EmptyView>.inset)
                .opacity(isOpen ? 1 : 0)
        }
        .sectionHairline(showsBelowHeader: true)
        .id(id)
    }

    @ViewBuilder private func summary(_ name: CombinedBlockName) -> some View {
        if feature.hasNameInSummary {
            feature.combinedSummary
                .environment(\.overviewTitle, AnyView(name))
                // Nothing in an overview reacts by itself, so all of it does what the name does.
                .contentShape(.rect)
                .onTapGesture(perform: name.press)
        } else {
            VStack(alignment: .leading, spacing: 8) {
                name
                feature.combinedSummary.onPreferenceChange(DropdownHeadlineKey.self) { headline = $0 }
            }
        }
    }

    private func opened(_ detail: AnyView) -> some View {
        VStack(spacing: 12) {
            detail
            Button(action: openModule) {
                Text("Open \(Text(type(of: feature).displayName))", bundle: .module).frame(maxWidth: .infinity)
            }
            .controlSize(.large)
        }
    }

    private func toggle() {
        withAnimation(DisclosureMotion.animation(reduceMotion: reduceMotion)) { selection?.toggle(id) }
    }
}

/// The name of a module in its block, with a chevron that says what a click does.
private struct CombinedBlockName: View {
    let feature: any Feature
    /// What stands at the other edge of its line, where no overview says it.
    let value: String?
    /// Whether the block is open; nil for one that can't open, whose name leads to the module.
    let isOpen: Bool?
    let press: @MainActor () -> Void

    var body: some View {
        Button(action: press) {
            HStack(alignment: .firstTextBaseline, spacing: 5) {
                Text(type(of: feature).displayName).font(.body.weight(.semibold)).lineLimit(1)
                RowChevron(direction: isOpen.map { $0 ? .up : .down } ?? .right)
                if let value {
                    Spacer(minLength: 8)
                    Text(verbatim: value).monospacedDigit().lineLimit(1)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(type(of: feature).displayName))
        .accessibilityValue(
            Text(verbatim: [value, state].compactMap(\.self).formatted(.list(type: .and, width: .narrow)))
        )
        .accessibilityHint(isOpen == nil ? Text("Opens its dropdown.", bundle: .module) : Text(verbatim: ""))
    }

    private var state: String? {
        isOpen.map {
            $0 ? String(localized: "Expanded", bundle: .module) : String(localized: "Collapsed", bundle: .module)
        }
    }
}
