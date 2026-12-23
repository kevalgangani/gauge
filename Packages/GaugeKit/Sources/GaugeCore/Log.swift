import Foundation
import os

/// Shared unified-logging setup, so every module logs under one subsystem.
///
/// View logs with Console.app or `log stream --predicate 'subsystem == "io.github.keval6706.gauge"'`
/// (debug builds log under `io.github.keval6706.gauge.dev`; use your bundle identifier if you
/// build under another one).
public enum Log {
    /// The unified-logging subsystem for all of Gauge: the app's bundle identifier, so a
    /// fork with its own identifier logs under it.
    public static let subsystem = subsystem(bundleIdentifier: Bundle.main.bundleIdentifier)

    /// The subsystem for `bundleIdentifier`, or Gauge's default identifier when there is
    /// none (for example in a command-line tool).
    static func subsystem(bundleIdentifier: String?) -> String {
        bundleIdentifier ?? "io.github.keval6706.gauge"
    }

    /// Returns a logger for one area of the app, such as a feature's id (`"cpu"`).
    public static func logger(category: String) -> Logger {
        Logger(subsystem: subsystem, category: category)
    }
}
