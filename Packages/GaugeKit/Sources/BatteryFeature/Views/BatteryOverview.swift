import GaugeCore
import GaugeUI
import SwiftUI

/// The first section: a picture of the battery, its charge, what it is doing and how long that
/// takes.
struct BatteryOverview: View {
    let snapshot: BatterySnapshot?
    let loadState: LoadState
    /// The charge below which it is red; nil while the warning is off.
    let lowChargeLimit: Double?
    @Environment(\.dropdownPalette) private var palette
    @Environment(\.isDropdownSummary) private var isSummary
    /// What the menu bar item said last, so the two turn back together.
    @Environment(\.warningStates) private var warnings

    /// Whether the charge is low by the menu bar item's rule: at or below `limit` on battery power,
    /// and a little above it while it `wasLow`.
    static func isLow(_ snapshot: BatterySnapshot?, limit: Double?, wasLow: Bool) -> Bool {
        guard let limit else { return false }
        let charge = snapshot?.isOnACPower == false ? snapshot?.charge : nil
        return BatteryMonitor.warningRule.isTriggered(
            value: charge, threshold: limit, enabled: true, wasTriggered: wasLow)
    }

    private var isLow: Bool {
        let wasLow = lowChargeLimit.map { warnings?.isPast($0, itemID: BatteryMonitor.id.rawValue) == true }
        return Self.isLow(snapshot, limit: lowChargeLimit, wasLow: wasLow ?? false)
    }

    var body: some View {
        OverviewSection {
            BatteryPicture(
                charge: snapshot?.charge, overlay: overlay,
                color: isLow ? .red : palette.color(BatteryDropdown.charge), isSmall: isSummary)
        } texts: {
            readings
        }
    }

    private var overlay: BatteryGlyph.Overlay {
        guard let snapshot else { return .none }
        return BatteryGlyph.for(
            level: snapshot.charge, isOnACPower: snapshot.isOnACPower, isCharging: snapshot.state == .charging
        ).overlay
    }

    @ViewBuilder private var readings: some View {
        if loadState == .loading {
            LoadingIndicator()
        } else {
            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: snapshot.map { Formatters.percent($0.charge) } ?? "—")
                    .font(isSummary ? .body.weight(.semibold) : .title.weight(.bold))
                    .monospacedDigit()
                    // Without a reading the line below says it; the dash is for the eye.
                    .accessibilityHidden(snapshot == nil)
                if let snapshot {
                    // The red picture alone would say it by colour only.
                    Text(verbatim: isLow ? BatteryText.lowBattery : BatteryText.stateName(snapshot.state))
                    Text(verbatim: BatteryText.stateDetail(snapshot.state, minutes: snapshot.minutesRemaining))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                } else {
                    Text("No data", bundle: .module).foregroundStyle(.secondary)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityElement(children: .combine)
        }
    }
}

/// A battery filled to its charge, with a bolt or a plug over it on external power.
private struct BatteryPicture: View {
    let charge: Double?
    let overlay: BatteryGlyph.Overlay
    let color: Color
    let isSmall: Bool

    var body: some View {
        let scale: CGFloat = isSmall ? 0.5 : 1
        let body = CGSize(width: 96 * scale, height: 48 * scale)
        let inset = 5 * scale
        HStack(spacing: 2 * scale) {
            ZStack(alignment: .leading) {
                RoundedRectangle(cornerRadius: 12 * scale, style: .continuous)
                    .strokeBorder(.secondary, lineWidth: 3 * scale)
                RoundedRectangle(cornerRadius: 8 * scale, style: .continuous)
                    .fill(color)
                    .frame(width: (body.width - 2 * inset) * min(max(charge ?? 0, 0), 1))
                    .padding(inset)
            }
            .frame(width: body.width, height: body.height)
            .overlay {
                if let symbol = overlay.symbolName {
                    OutlinedSymbol(name: symbol, size: 22 * scale, outline: 1.5 * scale)
                }
            }
            Capsule().fill(.secondary).frame(width: 5 * scale, height: 16 * scale)
        }
        .dimmedWhenUnavailable(charge == nil)
        .accessibilityHidden(true)
    }
}

/// A symbol in the text's colour with an outline in the background's, so it reads over the fill and
/// over the empty part, in light and dark.
private struct OutlinedSymbol: View {
    let name: String
    let size: CGFloat
    let outline: CGFloat

    var body: some View {
        let symbol = Image(systemName: name).font(.system(size: size, weight: .semibold))
        ZStack {
            ForEach(0..<8, id: \.self) { step in
                let angle = Double(step) * .pi / 4
                symbol
                    .foregroundStyle(Color(nsColor: .windowBackgroundColor))
                    .offset(x: outline * cos(angle), y: outline * sin(angle))
            }
            symbol.foregroundStyle(.primary)
        }
    }
}
