// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "GaugeKit",
    // User-facing strings live in each module's Localizable.xcstrings and are looked
    // up with `bundle: .module`.
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    products: [
        // The app links only these three. Feature modules are reached through
        // GaugeFeatures, so adding a feature never touches the Xcode project.
        .library(name: "GaugeCore", targets: ["GaugeCore"]),
        // HotkeyKit rides in the GaugeUI product so the app gets it without a new entry in
        // the Xcode project's package list.
        .library(name: "GaugeUI", targets: ["GaugeUI", "HotkeyKit"]),
        .library(name: "GaugeFeatures", targets: ["GaugeFeatures"]),
        .library(name: "HistoryKit", targets: ["HistoryKit"]),
        // For the app's tests, which draw and check whole pages.
        .library(name: "GaugeTestSupport", targets: ["GaugeTestSupport"]),
        .executable(name: "sensor-probe", targets: ["sensor-probe"]),
    ],
    dependencies: [
        .package(url: "https://github.com/apple/swift-collections", from: "1.7.7"),
        .package(url: "https://github.com/apple/swift-argument-parser", from: "1.8.2"),
        // Global hotkeys for the module dropdowns: registration and the shortcut recorder (MIT).
        .package(url: "https://github.com/sindresorhus/KeyboardShortcuts", from: "3.1.0"),
    ],
    targets: [
        .target(
            name: "GaugeCore",
            dependencies: [.product(name: "DequeModule", package: "swift-collections")],
            resources: [.process("Resources/Localizable.xcstrings")]),
        .testTarget(
            name: "GaugeCoreTests", dependencies: ["GaugeCore", "GaugeTestSupport"]),
        // Shared by all tests: views drawn to images or read as VoiceOver does, isolated settings, and
        // settings as 1.7.0 saved them.
        .target(
            name: "GaugeTestSupport", dependencies: ["GaugeCore"], path: "Tests/GaugeTestSupport",
            resources: [.copy("Fixtures")]),
        .target(
            name: "GaugeUI", dependencies: ["GaugeCore", "SystemKit"],
            resources: [.process("Resources/Localizable.xcstrings")]),
        .testTarget(name: "GaugeUITests", dependencies: ["GaugeUI", "SystemKit", "GaugeTestSupport"]),
        .target(
            name: "HotkeyKit",
            dependencies: [.product(name: "KeyboardShortcuts", package: "KeyboardShortcuts")]),
        .testTarget(name: "HotkeyKitTests", dependencies: ["HotkeyKit", "GaugeTestSupport"]),
        // The one wrapper around the system's SQLite, for the modules that keep a database.
        .target(name: "SQLiteKit", linkerSettings: [.linkedLibrary("sqlite3")]),
        .testTarget(name: "SQLiteKitTests", dependencies: ["SQLiteKit"]),
        .target(name: "HistoryKit", dependencies: ["GaugeCore", "SQLiteKit"]),
        .testTarget(name: "HistoryKitTests", dependencies: ["HistoryKit", "GaugeCore"]),
        .target(
            name: "CPrivateHID",
            linkerSettings: [.linkedFramework("IOKit")]),
        .target(name: "CAtomicFloat"),
        .target(
            name: "SystemKit", dependencies: ["CPrivateHID", "CAtomicFloat"],
            linkerSettings: [
                .linkedFramework("SystemConfiguration"), .linkedFramework("CoreWLAN"),
                .linkedFramework("DiskArbitration"), .linkedFramework("CoreAudio"),
            ]),
        .testTarget(name: "SystemKitTests", dependencies: ["SystemKit", "GaugeTestSupport"]),
        .target(
            name: "CPUFeature", dependencies: ["GaugeCore", "GaugeUI", "SystemKit"],
            resources: [.process("Resources/Localizable.xcstrings")]),
        .testTarget(
            name: "CPUFeatureTests",
            dependencies: ["CPUFeature", "GaugeCore", "GaugeUI", "SystemKit", "GaugeTestSupport"]),
        .target(
            name: "BluetoothFeature", dependencies: ["GaugeCore", "GaugeUI", "SystemKit"],
            resources: [.process("Resources/Localizable.xcstrings")]),
        .testTarget(
            name: "BluetoothFeatureTests",
            dependencies: ["BluetoothFeature", "GaugeCore", "GaugeUI", "SystemKit", "GaugeTestSupport"]),
        .target(
            name: "GPUFeature", dependencies: ["GaugeCore", "GaugeUI", "SystemKit"],
            resources: [.process("Resources/Localizable.xcstrings")]),
        .testTarget(
            name: "GPUFeatureTests",
            dependencies: ["GPUFeature", "GaugeCore", "GaugeUI", "SystemKit", "GaugeTestSupport"]),
        .target(
            name: "MemoryFeature", dependencies: ["GaugeCore", "GaugeUI", "SystemKit"],
            resources: [.process("Resources/Localizable.xcstrings")]),
        .testTarget(
            name: "MemoryFeatureTests",
            dependencies: ["MemoryFeature", "GaugeCore", "GaugeUI", "SystemKit", "GaugeTestSupport"]),
        .target(
            name: "SensorsFeature", dependencies: ["GaugeCore", "GaugeUI", "SystemKit"],
            resources: [.process("Resources/Localizable.xcstrings"), .copy("Resources/SensorLabels.json")]),
        .testTarget(
            name: "SensorsFeatureTests",
            dependencies: ["SensorsFeature", "GaugeCore", "GaugeUI", "SystemKit", "GaugeTestSupport"]),
        .target(
            name: "NetworkFeature", dependencies: ["GaugeCore", "GaugeUI", "SystemKit"],
            resources: [.process("Resources/Localizable.xcstrings")],
            linkerSettings: [.linkedFramework("CoreLocation")]),
        .testTarget(
            name: "NetworkFeatureTests",
            dependencies: ["NetworkFeature", "GaugeCore", "GaugeUI", "SystemKit", "GaugeTestSupport"]),
        .target(
            name: "DiskFeature", dependencies: ["GaugeCore", "GaugeUI", "SystemKit"],
            resources: [.process("Resources/Localizable.xcstrings")]),
        .testTarget(
            name: "DiskFeatureTests",
            dependencies: ["DiskFeature", "GaugeCore", "GaugeUI", "SystemKit", "GaugeTestSupport"]),
        .target(
            name: "BatteryFeature", dependencies: ["GaugeCore", "GaugeUI", "SystemKit"],
            resources: [.process("Resources/Localizable.xcstrings")]),
        .testTarget(
            name: "BatteryFeatureTests",
            dependencies: ["BatteryFeature", "GaugeCore", "GaugeUI", "SystemKit", "GaugeTestSupport"]),
        .target(
            name: "SoundFeature", dependencies: ["GaugeCore", "GaugeUI", "SystemKit"],
            resources: [.process("Resources/Localizable.xcstrings")]),
        .testTarget(
            name: "SoundFeatureTests",
            dependencies: ["SoundFeature", "GaugeCore", "GaugeUI", "SystemKit", "GaugeTestSupport"]),
        .target(
            name: "KeepAwakeFeature", dependencies: ["GaugeCore", "GaugeUI", "SystemKit"],
            resources: [.process("Resources/Localizable.xcstrings")]),
        .testTarget(
            name: "KeepAwakeFeatureTests",
            dependencies: ["KeepAwakeFeature", "GaugeCore", "GaugeUI", "SystemKit", "GaugeTestSupport"]),
        // The time, a calendar and world clocks. It reads nothing of the system, so no SystemKit.
        .target(
            name: "ClockFeature", dependencies: ["GaugeCore", "GaugeUI"],
            resources: [.process("Resources/Localizable.xcstrings")]),
        .testTarget(name: "ClockFeatureTests", dependencies: ["ClockFeature", "GaugeCore", "GaugeTestSupport"]),
        // The App Switcher tool: lists windows, takes over ⌘Tab and switches to the chosen window.
        .target(
            name: "SwitcherFeature", dependencies: ["GaugeCore", "GaugeUI", "HotkeyKit", "SystemKit"],
            resources: [.process("Resources/Localizable.xcstrings")]),
        .testTarget(
            name: "SwitcherFeatureTests",
            dependencies: ["SwitcherFeature", "GaugeCore", "GaugeUI", "HotkeyKit", "GaugeTestSupport"]),
        // The Copy Text tool: reads the text in an area of the screen, in a process of its own.
        .target(
            name: "CopyTextFeature", dependencies: ["GaugeUI", "SystemKit"],
            resources: [.process("Resources/Localizable.xcstrings")]),
        .testTarget(name: "CopyTextFeatureTests", dependencies: ["CopyTextFeature", "GaugeUI", "GaugeTestSupport"]),
        // The Clipboard tool: keeps what was copied, to find and paste it again.
        .target(
            name: "ClipboardFeature", dependencies: ["GaugeCore", "GaugeUI", "SQLiteKit", "SystemKit"],
            resources: [.process("Resources/Localizable.xcstrings")]),
        .testTarget(
            name: "ClipboardFeatureTests",
            dependencies: ["ClipboardFeature", "GaugeUI", "SQLiteKit", "GaugeTestSupport"]),
        // The feature registry: depends on every feature module (one entry per feature).
        .target(
            name: "GaugeFeatures",
            dependencies: [
                "GaugeUI", "CPUFeature", "GPUFeature", "MemoryFeature", "SensorsFeature", "NetworkFeature",
                "DiskFeature", "BatteryFeature", "BluetoothFeature", "SoundFeature", "KeepAwakeFeature",
                "ClockFeature", "SwitcherFeature", "CopyTextFeature", "ClipboardFeature", "HotkeyKit",
            ]),
        .testTarget(
            name: "GaugeFeaturesTests",
            dependencies: [
                "GaugeFeatures", "GaugeUI", "SystemKit", "GaugeTestSupport", "CPUFeature", "GPUFeature",
                "MemoryFeature", "SensorsFeature", "NetworkFeature", "DiskFeature", "BatteryFeature",
                "BluetoothFeature", "KeepAwakeFeature", "ClockFeature", "SoundFeature", "SwitcherFeature",
                "CopyTextFeature", "ClipboardFeature",
            ],
            // Compiled against the code of 1.7.0 by the script beside it.
            exclude: ["Answers170"]),
        .executableTarget(
            name: "sensor-probe",
            dependencies: [
                "SystemKit",
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
            ]),
    ],
    swiftLanguageModes: [.v6]
)
