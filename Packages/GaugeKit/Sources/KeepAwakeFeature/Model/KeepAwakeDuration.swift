/// How long to keep the Mac awake, in the order the dropdown lists them.
enum KeepAwakeDuration: CaseIterable, Sendable {
    case thirtyMinutes
    case oneHour
    case twoHours
    case fiveHours
    case untilTurnedOff

    /// The time it lasts; `nil` for until turned off.
    var length: Duration? {
        switch self {
        case .thirtyMinutes: .seconds(30 * 60)
        case .oneHour: .seconds(60 * 60)
        case .twoHours: .seconds(2 * 60 * 60)
        case .fiveHours: .seconds(5 * 60 * 60)
        case .untilTurnedOff: nil
        }
    }
}

/// Why Keep Awake is off although the user turned it on, shown in the dropdown until it's closed.
enum KeepAwakeNotice: Equatable, Sendable {
    /// It stopped because the battery, now at `percent`, reached the limit.
    case stoppedForBattery(percent: Int)
    /// It didn't start because the battery, at `percent`, is already at or below the limit.
    case batteryTooLow(percent: Int)
    /// macOS refused the request to stay awake.
    case refused
}
