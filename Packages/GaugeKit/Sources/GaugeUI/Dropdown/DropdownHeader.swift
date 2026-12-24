import SwiftUI

extension EnvironmentValues {
    /// The module's own command, such as "Open Activity Monitor": the button at the left of a
    /// ``DropdownHeader``. The app sets it; `nil` leaves the button out.
    @Entry public var dropdownCommand: DropdownMenuItem?
    /// Leads back to the dropdown this one was opened from (``DropdownMenuItem/back(to:action:)``): the
    /// first button of a ``DropdownHeader``. The app sets it; `nil` leaves the button out.
    @Entry public var dropdownBack: DropdownMenuItem?
    /// Opens the Settings page of the module whose dropdown is shown: the gear at the right of a
    /// ``DropdownHeader``. The app sets it; `nil` leaves the button out.
    public var openModuleSettings: (@MainActor () -> Void)? {
        get { self[OpenModuleSettingsKey.self] }
        set { self[OpenModuleSettingsKey.self] = newValue }
    }
}

/// Written out because `@Entry` warns about closures: a new one updates every reader. Here that is
/// one header, set when the dropdown opens.
private struct OpenModuleSettingsKey: EnvironmentKey {
    static let defaultValue: (@MainActor () -> Void)? = nil
}

/// The title bar of every dropdown: the feature's name in the middle, its command
/// (`\.dropdownCommand`) on the left and a gear (`\.openModuleSettings`) on the right. A dropdown opened
/// from another one starts with a way back (`\.dropdownBack`).
///
/// VoiceOver reads the name as a heading. While monitoring is paused (`\.isMonitoringPaused`)
/// "Paused" stands under the name.
public struct DropdownHeader: View {
    private let title: LocalizedStringResource
    private let value: String?
    @Environment(\.isMonitoringPaused) private var isPaused
    @Environment(\.dropdownCommand) private var command
    @Environment(\.dropdownBack) private var back
    @Environment(\.openModuleSettings) private var openSettings

    /// The side of a button's clickable square.
    private static let buttonSide: CGFloat = 26
    /// How far the buttons reach into the dropdown's inset, so their symbols, not their
    /// squares, line up with the sections' edges.
    private static let buttonOutset: CGFloat = 6

    /// The line under the title: "Paused" while monitoring is paused, else none.
    static func statusText(isPaused: Bool) -> String? {
        isPaused ? String(localized: "Paused", bundle: .module) : nil
    }

    /// Creates a header.
    ///
    /// - Parameters:
    ///   - title: The feature name, for example "CPU".
    ///   - value: What the Combined dropdown shows beside the name of a module without an overview, for
    ///     example "2 devices"; see ``DropdownHeadlineKey``. Not drawn here. `nil` for a module with one, whose
    ///     ring says it, and while there is nothing to say.
    public init(title: LocalizedStringResource, value: String? = nil) {
        self.title = title
        self.value = value
    }

    /// The header.
    public var body: some View {
        // The same on both sides, so the title stays in the middle.
        let sideWidth = Self.buttonSide * (back == nil ? 1 : 2)
        HStack(spacing: 0) {
            HStack(spacing: 0) {
                if let back { button(back) }
                if let command { button(command) }
            }
            .frame(width: sideWidth, alignment: .leading)
            VStack(spacing: 0) {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                if let status = Self.statusText(isPaused: isPaused) {
                    Text(verbatim: status).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .lineLimit(1)
            .frame(maxWidth: .infinity)
            // Stacks, which take their room without a button too.
            HStack(spacing: 0) { settingsButton }.frame(width: sideWidth, alignment: .trailing)
        }
        .frame(minHeight: Self.buttonSide)
        .padding(.horizontal, -Self.buttonOutset)
        .preference(key: DropdownHeadlineKey.self, value: value)
    }

    private func button(_ item: DropdownMenuItem) -> some View {
        button(item.title, symbolName: item.symbolName, action: item.action).keyboardShortcut(item.shortcut)
    }

    @ViewBuilder private var settingsButton: some View {
        if let openSettings {
            button(
                LocalizedStringResource("Gauge Settings", bundle: .gaugeUI), symbolName: "gearshape",
                action: openSettings)
        }
    }

    private func button(
        _ title: LocalizedStringResource, symbolName: String, action: @escaping @MainActor () -> Void
    ) -> some View {
        Button(action: action) {
            DropdownSymbol(name: symbolName)
                .frame(width: Self.buttonSide, height: Self.buttonSide)
                .contentShape(.rect)
        }
        .buttonStyle(.borderless)
        .foregroundStyle(.secondary)
        .highlightsOnHover()
        .help(Text(title))
        .accessibilityLabel(Text(title))
    }
}
