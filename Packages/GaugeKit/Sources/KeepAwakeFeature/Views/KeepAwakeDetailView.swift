import GaugeUI
import SwiftUI

/// The Keep Awake dropdown: the time left in a ring, the times to choose from, whether the
/// display stays on too, and Turn Off.
struct KeepAwakeDetailView: View {
    let model: KeepAwakeModel
    @Bindable var preferences: KeepAwakePreferences

    @Environment(\.isDropdownSummary) private var isSummary

    var body: some View {
        DropdownContainer {
            // The value isn't drawn here: Combined shows it beside the module's name.
            DropdownHeader(
                title: KeepAwakeMonitor.displayName, context: nil, value: KeepAwakeText.value(model),
                unit: model.timeLeft == nil ? nil : String(localized: "left", bundle: .module))
        } content: {
            // In a Combined summary the sections have no space of their own.
            VStack(spacing: isSummary ? 8 : 0) {
                ring
                durations
                controls
            }
        }
        // Pause Monitoring doesn't end it, so the header doesn't say "Paused".
        .environment(\.isMonitoringPaused, false)
    }

    private var ring: some View {
        Tile(title: nil) {
            VStack(spacing: 8) {
                let reading = KeepAwakeRing.reading(model)
                RingView(
                    parts: KeepAwakeRing.parts(model), valueText: reading.value, unitText: reading.unit,
                    // With no time to count down, the module's name suits "On" and "Off".
                    label: model.timeLeft == nil
                        ? KeepAwakeMonitor.displayName
                        : LocalizedStringResource("Time left", bundle: .keepAwakeFeature)
                )
                .accessibilityValue(Text(verbatim: KeepAwakeRing.spokenValue(model)))
                if let caption = KeepAwakeRing.caption(model) {
                    Text(verbatim: caption).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity)
        }
    }

    /// The times to choose from, the one in use checked.
    private var durations: some View {
        Tile(title: nil) {
            VStack(spacing: 1) {
                ForEach(KeepAwakeDuration.allCases, id: \.self) { duration in
                    KeepAwakeRow(title: KeepAwakeText.title(duration), isChosen: model.duration == duration) {
                        model.turnOn(duration)
                    }
                }
            }
        }
    }

    /// The name at one edge and the switch at the other. The switch keeps the name for VoiceOver.
    private var displaySwitch: some View {
        let title = Text("Keep the display on too", bundle: .module)
        return HStack(spacing: 8) {
            title.accessibilityHidden(true)
            Spacer(minLength: 0)
            Toggle(isOn: $preferences.keepsDisplayOn) { title }
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
        }
    }

    private var controls: some View {
        Tile(title: nil) {
            displaySwitch
            Button {
                model.turnOff()
            } label: {
                Text("Turn Off", bundle: .module).frame(maxWidth: .infinity)
            }
            .controlSize(.large)
            .disabled(!model.isOn)
            if let notice = model.notice {
                WarningLabel(Text(verbatim: KeepAwakeText.notice(notice)))
            }
            if model.hasBattery {
                Text("Closing the lid still puts the Mac to sleep.", bundle: .module)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// One choice, checked like a menu's while it is in use. Click to start it, or start it again.
private struct KeepAwakeRow: View {
    let title: LocalizedStringResource
    let isChosen: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: "checkmark")
                    .fontWeight(.semibold)
                    .opacity(isChosen ? 1 : 0)
                    .accessibilityHidden(true)
                Text(title)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, RowOutset.horizontal)
            .padding(.vertical, 5)
            .background(.primary.opacity(isChosen ? 0.07 : 0), in: .rect(cornerRadius: 7, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .highlightsOnHover()
        .padding(.horizontal, -RowOutset.horizontal)
        .accessibilityAddTraits(isChosen ? [.isSelected] : [])
    }
}
