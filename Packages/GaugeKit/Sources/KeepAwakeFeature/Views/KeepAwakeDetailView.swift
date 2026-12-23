import GaugeUI
import SwiftUI

/// The Keep Awake dropdown: how long to keep the Mac awake, the time left, and Turn Off.
struct KeepAwakeDetailView: View {
    let model: KeepAwakeModel
    let preferences: KeepAwakePreferences

    var body: some View {
        DropdownContainer {
            DropdownHeader(
                title: KeepAwakeMonitor.displayName, context: context, value: KeepAwakeText.value(model),
                unit: model.timeLeft == nil ? nil : String(localized: "left", bundle: .module))
        } content: {
            KeepAwakeTile(model: model)
        }
        // Pause Monitoring doesn't end it, so the header doesn't say "Paused".
        .environment(\.isMonitoringPaused, false)
    }

    /// What becomes of the display while it's on, so a dark one isn't taken for a sleeping Mac.
    private var context: String? {
        guard model.isOn else { return nil }
        return String(
            localized: preferences.keepsDisplayOn ? "Display stays on" : "Display can turn off", bundle: .module)
    }
}

/// The times to choose from, the one in use checked, then Turn Off and what to know.
struct KeepAwakeTile: View {
    let model: KeepAwakeModel

    var body: some View {
        Tile(title: LocalizedStringResource("Keep This Mac Awake", bundle: .keepAwakeFeature)) {
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(KeepAwakeDuration.allCases, id: \.self) { duration in
                        KeepAwakeRow(title: KeepAwakeText.title(duration), isChosen: model.duration == duration) {
                            model.turnOn(duration)
                        }
                    }
                }
                if let notice = model.notice {
                    Label {
                        Text(verbatim: KeepAwakeText.notice(notice)).fixedSize(horizontal: false, vertical: true)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
                    }
                    .font(.callout)
                }
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if model.hasBattery {
                        Text("Closing the lid still puts the Mac to sleep.", bundle: .module)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Button {
                        model.turnOff()
                    } label: {
                        Text("Turn Off", bundle: .module)
                    }
                    .disabled(!model.isOn)
                }
            }
        }
    }
}

/// One choice, checked like a menu's while it is in use. Click to start it, or start it again.
private struct KeepAwakeRow: View {
    let title: LocalizedStringResource
    let isChosen: Bool
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                Image(systemName: "checkmark")
                    .font(.callout.weight(.semibold))
                    .opacity(isChosen ? 1 : 0)
                    .accessibilityHidden(true)
                Text(title)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 4)
            .background {
                RoundedRectangle(cornerRadius: 7, style: .continuous).fill(.primary.opacity(isHovering ? 0.07 : 0))
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .background { HoverTracker { hovering, _ in isHovering = hovering } }
        .padding(.horizontal, -5)
        .accessibilityAddTraits(isChosen ? [.isSelected] : [])
    }
}
