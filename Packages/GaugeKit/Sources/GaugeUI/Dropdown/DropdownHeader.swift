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
/// The value isn't drawn here, because the dropdown's ``OverviewSection`` shows it. The header
/// publishes it through ``DropdownHeadlineKey`` for the Combined dropdown.
/// VoiceOver reads the name as a heading. While monitoring is paused (`\.isMonitoringPaused`)
/// "Paused" stands under the name.
public struct DropdownHeader: View {
    /// One of several values of a header's reading, such as the network download rate.
    public struct StackedValue: Sendable {
        /// The SF Symbol drawn before the value, for example "arrow.down".
        public let symbol: String
        /// What VoiceOver calls the value, for example "Download".
        public let label: LocalizedStringResource
        /// The formatted value, for example "4.2 MB/s".
        public let value: String

        /// Creates a stacked value.
        public init(symbol: String, label: LocalizedStringResource, value: String) {
            self.symbol = symbol
            self.label = label
            self.value = value
        }
    }

    private let title: LocalizedStringResource
    /// The reading the Combined dropdown shows beside the module's name.
    let headline: DropdownHeadline?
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

    /// Creates a header for a dropdown with one headline value.
    ///
    /// - Parameters:
    ///   - title: The feature name, for example "CPU".
    ///   - context: What the feature runs on, for example "Apple M4 Max · 14 cores". Not drawn:
    ///     the overview has a row for it.
    ///   - value: The formatted value without its unit, for example "38"; `nil` for none.
    ///   - unit: The value's unit, for example "%".
    ///   - isLoading: Whether no data has arrived yet. Not drawn: the overview shows it.
    public init(
        title: LocalizedStringResource, context: String?, value: String?, unit: String?, isLoading: Bool = false
    ) {
        self.title = title
        self.headline = .single(value: value, unit: unit)
    }

    /// Creates a header for a dropdown with several headline values, such as network ↓ and ↑.
    ///
    /// - Parameters:
    ///   - title: The feature name.
    ///   - context: What the feature runs on. Not drawn: the overview has a row for it.
    ///   - values: The values, in order.
    public init(title: LocalizedStringResource, context: String?, values: [StackedValue]) {
        self.title = title
        self.headline = .stacked(values)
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
        .preference(key: DropdownHeadlineKey.self, value: headline)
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
