import Foundation

/// What a menu bar item shows right now, independent of the chosen style.
public struct MenuBarReading: Sendable, Equatable {
    /// The formatted value, for example "38%"; `nil` means no live value (renders "—").
    public var valueText: String?
    /// The value as a 0...1 fraction for rings, bars and Gauge's own icons, which fill up with
    /// it; `nil` draws an empty meter.
    public var fraction: Double?
    /// Recent values, oldest first, for the graph style: at most the ``historyLength`` newest.
    public var history: [Double]
    /// The range the graph plots `history` in.
    public var historyRange: ClosedRange<Double>
    /// The number compared with the item's `WarningRule` (CPU: the load fraction).
    public var warningValue: Double?
    /// Whether the item can be past its limit at all now. False says all is well without a
    /// ``warningValue``, such as a low battery that is plugged in, while a missing value on its
    /// own says nothing either way.
    public var warningApplies: Bool
    /// Two stacked values for two-way items (network ↓/↑, disk read/write); `nil` for
    /// single-value items. See ``MenuBarLabel`` for how each style draws a pair.
    public var pair: MenuBarPair?
    /// A symbol that replaces the item's own for this reading, for example the battery on its
    /// charger; `nil` shows ``MenuBarItem/symbolName``.
    public var symbolName: String?
    /// A small symbol drawn over the item's symbol, for example the bolt on a charging
    /// battery; `nil` draws none.
    public var symbolOverlay: MenuBarSymbolOverlay?
    /// A short state VoiceOver reads after the value, for example "charging"; `nil` reads
    /// the value alone. Already localized.
    public var spokenStatus: String?
    /// Two on/off indicators drawn as stacked dots in place of the value text (memory
    /// paging in and out); `nil` for items with a value. ``valueText`` is then only what
    /// VoiceOver reads, for example "Paging in, not paging out".
    public var activity: MenuBarActivity?
    /// Which of the symbol and the value text Symbol & Value draws: both by default; the
    /// symbol alone (the value text is then only spoken) or the text alone.
    public var valueLayout: MenuBarValueLayout
    /// Whether to dim the symbol and text although there is a value, for an "off" state
    /// such as a VPN that isn't connected.
    public var isDimmed: Bool
    /// What VoiceOver reads in place of ``valueText`` when the shown text doesn't speak
    /// well, such as a flag emoji read as its country's name; `nil` reads ``valueText``.
    /// Already localized.
    public var spokenValue: String?
    /// Texts as wide as the widest value this item shows, for example "100%". The value
    /// text keeps the width of the widest of these and itself, with the room left over behind
    /// it, so the item doesn't change width as the value changes.
    public var reservedValueTexts: [String]

    /// How many samples ``history`` holds. The live buffers keep more, for the dropdown's graphs.
    public static let historyLength = 300

    /// The newest ``historyLength`` of `samples`: the part ``history`` keeps. A graph range
    /// worked out from the samples must be worked out from these.
    public static func recent<Sample>(_ samples: [Sample]) -> [Sample] {
        samples.count > historyLength ? Array(samples.suffix(historyLength)) : samples
    }

    /// Creates a reading, keeping the ``recent(_:)`` part of `history`.
    public init(
        valueText: String?,
        fraction: Double?,
        history: [Double] = [],
        historyRange: ClosedRange<Double> = 0...1,
        warningValue: Double?,
        warningApplies: Bool = true,
        pair: MenuBarPair? = nil,
        symbolName: String? = nil,
        symbolOverlay: MenuBarSymbolOverlay? = nil,
        spokenStatus: String? = nil,
        activity: MenuBarActivity? = nil,
        valueLayout: MenuBarValueLayout = .symbolAndText,
        isDimmed: Bool = false,
        spokenValue: String? = nil,
        reservedValueTexts: [String] = []
    ) {
        self.valueText = valueText
        self.fraction = fraction
        self.history = Self.recent(history)
        self.historyRange = historyRange
        self.warningValue = warningValue
        self.warningApplies = warningApplies
        self.pair = pair
        self.symbolName = symbolName
        self.symbolOverlay = symbolOverlay
        self.spokenStatus = spokenStatus
        self.activity = activity
        self.valueLayout = valueLayout
        self.isDimmed = isDimmed
        self.spokenValue = spokenValue
        self.reservedValueTexts = reservedValueTexts
    }

    /// Whether there is a live value.
    public var isAvailable: Bool { valueText != nil }
}

/// Two stacked values for two-way items (network ↓/↑, disk read/write).
public struct MenuBarPair: Sendable, Equatable {
    /// One of the two values: its symbol, spoken label, text and meter fraction.
    public struct Half: Sendable, Equatable {
        /// SF Symbol drawn before the value, for example "arrow.down". Empty for a pair that is
        /// only for the Stack style, such as a clock's city and time: Symbol & Value and Label &
        /// Value then draw the reading's own value.
        public var symbol: String
        /// What VoiceOver reads before the value, for example "Download".
        public var label: LocalizedStringResource
        /// The formatted value; `nil` renders "—".
        public var valueText: String?
        /// The value as a 0...1 fraction for the Bar style; `nil` draws an empty bar.
        public var fraction: Double?

        /// Creates one half of a pair.
        public init(symbol: String, label: LocalizedStringResource, valueText: String?, fraction: Double?) {
            self.symbol = symbol
            self.label = label
            self.valueText = valueText
            self.fraction = fraction
        }
    }

    /// The upper line or left bar (network: download).
    public var top: Half
    /// The lower line or right bar (network: upload).
    public var bottom: Half
    /// Texts the stacked lines' value column is at least as wide as, for example the widest
    /// usual rates, so the item keeps one width as values change. The rates are
    /// right-aligned in it, and it widens only for a value that doesn't fit. Empty sizes
    /// the column to the values.
    public var reservedValueTexts: [String]

    /// Creates a pair.
    public init(top: Half, bottom: Half, reservedValueTexts: [String] = []) {
        self.top = top
        self.bottom = bottom
        self.reservedValueTexts = reservedValueTexts
    }

    /// Whether both halves have a symbol to draw before their value.
    var hasSymbols: Bool { !top.symbol.isEmpty && !bottom.symbol.isEmpty }
}

/// Two on/off indicators, such as memory paging in (top) and out (bottom).
public struct MenuBarActivity: Sendable, Equatable {
    /// Whether the upper indicator is on (filled).
    public var top: Bool
    /// Whether the lower indicator is on (filled).
    public var bottom: Bool

    /// Creates an activity pair.
    public init(top: Bool, bottom: Bool) {
        self.top = top
        self.bottom = bottom
    }
}

/// What the Symbol & Value style draws of an item.
public enum MenuBarValueLayout: Sendable, Equatable {
    /// The symbol, then the value text.
    case symbolAndText
    /// The symbol alone; the value text is only spoken.
    case symbolOnly
    /// The value text alone, without the item's symbol.
    case textOnly
}
