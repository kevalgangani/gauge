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

    /// Whether the charge is low by the menu bar item's rule: below `limit` on battery power.
    static func isLow(_ snapshot: BatterySnapshot?, limit: Double?) -> Bool {
        guard let snapshot, let limit else { return false }
        return !snapshot.isOnACPower && snapshot.charge < limit
    }

    private var isLow: Bool { Self.isLow(snapshot, limit: lowChargeLimit) }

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
                    .foregroundStyle(isLow ? AnyShapeStyle(.red) : AnyShapeStyle(.primary))
                if let snapshot {
                    Text(verbatim: BatteryText.stateName(snapshot.state))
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
                    Image(systemName: symbol)
                        .font(.system(size: 22 * scale, weight: .semibold))
                        .foregroundStyle(.white)
                        // Stays readable over the empty part.
                        .shadow(color: .black.opacity(0.55), radius: 1.5)
                }
            }
            Capsule().fill(.secondary).frame(width: 5 * scale, height: 16 * scale)
        }
        .dimmedWhenUnavailable(charge == nil)
        .accessibilityHidden(true)
    }
}
