import GaugeCore
import SwiftUI

/// One plotted series in a history chart.
public struct HistoryLine: Sendable {
    /// The stored series key, fully qualified with the item, such as "network.upload".
    public let seriesKey: String
    /// The series name shown in the legend, hover annotation and summaries.
    public let label: LocalizedStringResource
    /// The series colour; use a ``GaugeColor`` member.
    public let color: Color
    /// The ``DropdownColorWell`` whose colour the user can change it with; nil for one that is fixed.
    public let wellID: String?

    /// Creates a series.
    public init(seriesKey: String, label: LocalizedStringResource, color: Color, wellID: String? = nil) {
        self.seriesKey = seriesKey
        self.label = label
        self.color = color
        self.wellID = wellID
    }

    /// The line in the colour the user picked for it, if any.
    func colored(by palette: DropdownPalette) -> HistoryLine {
        let color = wellID.flatMap(palette.override) ?? color
        return HistoryLine(seriesKey: seriesKey, label: label, color: color, wellID: wellID)
    }
}

/// How a history chart picks its value axis.
public enum HistoryScale: Sendable, Equatable {
    /// Always this range, such as `0...1` for a fraction. With a mirrored layout it must be
    /// symmetric around zero.
    case fixed(ClosedRange<Double>)
    /// From zero to the largest bucket maximum, never less than `floor`.
    case peak(floor: Double)
    /// Symmetric around zero, reaching the largest magnitude, never less than `floor`.
    case signedPeak(floor: Double)
}

/// What one chart in the history window draws (spec §5.9).
public struct HistoryChartSpec: Identifiable, Sendable {
    /// How the series share the chart.
    public enum Layout: Sendable {
        /// Overlaid lines on one axis.
        case lines([HistoryLine])
        /// `up` above a zero line and `down` mirrored below it, on one shared scale.
        case mirrored(up: HistoryLine, down: HistoryLine)  // swiftlint:disable:this identifier_name
    }

    /// Stable identifier, unique within one window.
    public let id: String
    /// The section title, such as "Network".
    public let title: LocalizedStringResource
    /// What the chart's history is of, where a sentence says it ("Fan history, last hour"): the title
    /// unless that reads wrong before "history".
    public let subject: LocalizedStringResource
    /// How the series share the chart.
    public let layout: Layout
    /// How the value axis is chosen. A `.fixed` range used with `.mirrored` must be symmetric
    /// around zero (such as `-1...1`), because the lower half plots negated values.
    public let scale: HistoryScale
    /// Whether the areas below the lines are filled, in every range. `false` is for values that cross
    /// and aren't parts of anything, such as the load averages.
    public let isFilled: Bool
    /// Formats a raw value for the axis, legend, annotation and VoiceOver.
    public let format: @Sendable (Double) -> String

    /// Every series in drawing order.
    public var lines: [HistoryLine] {
        switch layout {
        case .lines(let lines): lines
        case .mirrored(let upper, let lower): [upper, lower]
        }
    }

    /// Whether one line is drawn above a zero line and the other below it.
    var isMirrored: Bool {
        if case .mirrored = layout { return true }
        return false
    }

    /// The stored keys of ``lines``.
    public var seriesKeys: [String] { lines.map(\.seriesKey) }

    /// Creates a chart description.
    public init(
        id: String, title: LocalizedStringResource, subject: LocalizedStringResource? = nil, layout: Layout,
        scale: HistoryScale, isFilled: Bool = true,
        format: @escaping @Sendable (Double) -> String
    ) {
        self.id = id
        self.title = title
        self.subject = subject ?? title
        self.layout = layout
        self.scale = scale
        self.isFilled = isFilled
        self.format = format
    }
}

extension HistoryChartSpec {
    /// The chart with its lines in the user's colours, so history matches the live graph.
    func colored(by palette: DropdownPalette) -> HistoryChartSpec {
        let layout: Layout =
            switch layout {
            case .lines(let lines): .lines(lines.map { $0.colored(by: palette) })
            case .mirrored(let upper, let lower):
                .mirrored(up: upper.colored(by: palette), down: lower.colored(by: palette))
            }
        return HistoryChartSpec(
            id: id, title: title, subject: subject, layout: layout, scale: scale, isFilled: isFilled,
            format: format)
    }
}

/// Fetches the buckets of `seriesKeys` for a range. GaugeUI never touches the store itself.
public typealias HistoryLoader = @Sendable ([String], HistoryRange) async -> HistoryLoadResult

/// What a ``HistoryLoader`` found.
public enum HistoryLoadResult: Sendable {
    /// Buckets per series key, oldest first; missing keys have no history.
    case points([String: [HistoryPoint]])
    /// The user turned history off.
    case off
    /// History is on but the store can't be read.
    case unavailable
}
